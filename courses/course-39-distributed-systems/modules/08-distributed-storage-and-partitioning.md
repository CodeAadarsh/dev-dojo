# Distributed Storage and Partitioning

When Discord announced they'd migrated from Cassandra to ScyllaDB in 2023 and then began migrating to a custom FoundationDB-backed system, the core problem they cited was partition hot spots: a small number of Discord channels with extremely high message throughput caused single Cassandra partitions to receive disproportionate write load. The partition key (channel_id) was well-chosen for read access patterns but terrible for write distribution. Understanding **why** requires a thorough understanding of consistent hashing, range partitioning, virtual nodes, and hot-spot handling — the content of this module.

---

## 1. The Partitioning Problem

A single node can store ~1–10 TB of data before storage, throughput, or memory limits are hit. Beyond that, data must be split across N nodes. The fundamental problem: **given a key K, which node(s) own it?**

Desired properties:
1. **Uniform distribution**: each node gets roughly 1/N of the data
2. **Minimal movement on node addition/removal**: adding/removing a node moves only O(1/N) of data
3. **Fast lookup**: determining a key's node must be O(1) or O(log N)

### Naive Hash Partitioning

```
node = hash(key) % N
```

Simple. But adding one node changes N, causing ~(N-1)/N of all keys to move to different nodes. For a 10-node cluster becoming 11, 91% of data moves. Unacceptable.

---

## 2. Consistent Hashing

Consistent hashing (Karger et al., 1997, used in DynamoDB, Cassandra, Memcached) places both nodes and keys on a **virtual ring** of hash space [0, 2^128).

```
Hash Ring:

           key="user:5" → hash → 23
           key="order:7" → hash → 61
           key="cart:2" → hash → 87

                    0
                 ┌──┴──┐
            N4(90)   N1(15)
            │              │
     key cart:2            key user:5
            │              │
            N3(70)       N2(40)
                 └──┬──┘
                    50
              key order:7

Routing: key → hash → walk clockwise to find next node.
  user:5 (23) → clockwise → N2 (40)  ← owner
  order:7 (61) → clockwise → N3 (70) ← owner
  cart:2 (87) → clockwise → N4 (90)  ← owner
```

**Adding a node**: a new node N5 at position 55 takes ownership of keys in (40, 55] from N3. Only O(K/N) keys move.

**Removing a node**: N3's keys (40, 70] shift to N4 (the next node clockwise). Only O(K/N) keys move.

This O(1/N) property is what makes consistent hashing valuable.

---

## 3. Virtual Nodes (vnodes)

A naive consistent hashing implementation places each physical node at one position on the ring. The result: uneven load distribution (depending on hash collisions). Adding/removing a node moves load from/to only its direct neighbor.

**Virtual nodes** place each physical node at **V positions** on the ring (V = 100–300 in Cassandra):

```
Physical node N1 → virtual positions: {7, 34, 72, 91, ...}  (V positions)
Physical node N2 → virtual positions: {15, 48, 65, 83, ...}
Physical node N3 → virtual positions: {23, 55, 79, 97, ...}

Ring (sorted): 7(N1), 15(N2), 23(N3), 34(N1), 48(N2), 55(N3), ...
```

Benefits of vnodes:
1. **More uniform load distribution**: with V virtual nodes per physical node, the variance in load decreases by ~√V. For V=256, load is very close to 1/N per node.
2. **Smoother rebalancing**: when a node is added, it claims V positions spread across the ring, taking a little data from every existing node rather than a lot from one.
3. **Non-uniform capacity**: a node with 2× storage can be assigned 2V virtual positions, naturally receiving 2× the data.

```
Load distribution comparison:
  3 physical nodes, no vnodes: ~33%/33%/33% (ideal but sensitive to hash)
  3 physical nodes, V=256 each: distribution variance < 2%
```

**Cost of vnodes**: each virtual node is a separate token in Cassandra's token ring. With 300 nodes × 256 vnodes = 76,800 ring entries. Gossip state size grows with the number of tokens. Cassandra recommends lowering V when the cluster is very large.

---

## 4. Rendezvous Hashing (Highest Random Weight)

An alternative to consistent hashing: for each key K, compute `weight(K, node_i)` for all N nodes and assign K to the node with the highest weight:

```python
def assign(key, nodes):
    return max(nodes, key=lambda n: hash(key + ":" + n))
```

Properties:
- As uniform as consistent hashing
- Minimal disruption when nodes are added/removed (same O(K/N) movement)
- **No ring data structure needed**: the assignment is computed on the fly
- Slower lookup: O(N) rather than O(log N) for large N
- Used in: Varnish CDN cache (consistent hashing variant), HAProxy (rendezvous), Nginx upstream hash

---

## 5. Range Partitioning

Consistent hash partitioning assigns keys to nodes by hash value, destroying sort order. For range scans (give me all orders between timestamps T1 and T2), hash partitioning is useless — you'd have to query all nodes.

**Range partitioning** divides the key space into contiguous ranges, with each range owned by one node:

```
Key space: [A, Z)
  Range 1: [A, H)  → Node 1
  Range 2: [H, P)  → Node 2
  Range 3: [P, Z)  → Node 3

Range scan "customers M–O": only queries Node 2.
```

**Used by**: HBase, Bigtable, TiDB (TiKV uses range partitioning over raw keys), CockroachDB.

### Split and Merge

Range partitions (called "tablets" in Bigtable, "regions" in HBase, "ranges" in CockroachDB) split when they grow beyond a size threshold (typically 64MB–256MB):

```
Region [A, H) grows to 512MB → split into [A, D) and [D, H)
  New range [D, H) assigned to Node 4 (which has spare capacity)
```

Splits generate I/O (copying ~half the region to the new location) and can cause brief unavailability. Systems like TiDB use Raft for each range, so split just means creating a new Raft group for the new range.

---

## 6. Hot Spots and Mitigation

A **hot spot** is a partition that receives disproportionately more traffic than others. Common causes:

**Sequential keys**: If your partition key is a timestamp or auto-increment ID, all new writes go to the last range. This is the classic "append-only" anti-pattern:
```
Range: [0, 1000) [1000, 2000) [2000, 3000)   [3000, ∞)
Load:  low        low          low             ALL WRITES ← hot spot
```

**Celebrity problem**: A specific user (celebrity, viral post) generates 1000× more reads than average. The partition for `user_id=777777` (Justin Bieber's Twitter timeline) overloads its shard.

### Hot-Spot Mitigation Techniques

**Salting (hash + range hybrid)**:
```python
# Instead of:  partition_key = "user_123"
# Use:         partition_key = f"user_123#{hash(user_id) % 10}"
# → distributes across 10 partitions, but queries now need to query all 10
```

**Write sharding with read-time fan-out**:
- Write counter increments to `counter_shard_{0..N}` (uniform distribution)
- Read the counter by summing all N shards

**Time-bucket keys**:
```
Instead of: timestamp-based sequential key
Use: (bucket=hash(id) % 100, timestamp)
  → 100 write destinations, still time-ordered within each bucket
```

**Application-level caching for celebrity reads**: a Memcached/Redis layer absorbs read hot spots that consistent hashing alone can't solve.

---

## 7. LSM Trees vs B-Trees in Distributed Context

The underlying storage engine affects write throughput, compaction overhead, and read amplification — all of which matter for distributed partitioning decisions.

### B-Tree (PostgreSQL, MySQL InnoDB)

```
B-Tree structure:
         [20, 40, 60]              ← root node
        /    │    │    \
  [5,10]  [25,30] [45,50] [65,75]  ← internal nodes
  │          │       │        │
 leaf nodes (data)
```

Writes: in-place updates, random I/O. Reads: O(log N) with minimal read amplification. Write amplification: ~O(log N). Point reads and range scans are fast (data is sorted).

Good for: OLTP with many small updates, mix of reads and writes, low write amplification when data fits in memory.

### LSM Tree (Cassandra, RocksDB, LevelDB, TiKV)

```
LSM Write Path:
  Write → MemTable (in-memory sorted buffer)
       → WAL (write-ahead log, sequential disk I/O)
       When MemTable is full:
       → Flush to L0 SSTable (immutable sorted file on disk)
       → Background compaction merges L0 → L1 → L2 (sorted merge)

               MemTable (RAM)
                   │
                   │ flush
                   ▼
  L0: [SST1][SST2][SST3]       ← unsorted at L0, compacted into L1
  L1: [SST-merged]              ← sorted, 10MB per file
  L2: [SST-merged]              ← sorted, 100MB per file
  L3: [SST-merged]              ← sorted, 1GB per file
```

Writes: always sequential (write to MemTable + WAL). Very high write throughput. Reads: potentially need to check all levels (read amplification = O(levels)). Background compaction consumes I/O.

**Write amplification**: the same data is written multiple times as it moves through levels. For 7 levels with 10× size ratio: ~40× write amplification.

**Read amplification**: in the worst case, a point read checks every level (Bloom filters reduce this to ~1–2 disk reads in practice).

**Space amplification**: old versions of data are not deleted until compaction runs. Tombstones (deletes) also accumulate until compacted.

**When to use LSM**: write-heavy workloads (high ingestion rate), where you can tolerate higher read latency and have headroom for background compaction I/O.

**When to use B-Tree**: read-heavy OLTP, mixed read/write, when write amplification is a concern for SSD wear, when you need predictable read latency.

---

## Debugging

**1. Use `nodetool ring` to visualize token distribution.** An uneven distribution (some nodes owning 20% of the ring, others 5%) causes load imbalance. With vnodes, re-distribution is a `nodetool move` away.

**2. Identify hot partitions with per-partition throughput metrics.** Cassandra exposes per-table but not per-partition metrics by default. Use write amplification metrics or instrument at the application layer (count writes per partition key). A partition receiving >10× average traffic is a hot spot.

**3. For range partitioning (HBase/TiDB), watch region split storms.** If many regions split simultaneously (e.g., after a bulk load), the resulting region moves can overload the master (HBase) or PD (TiDB). Use pre-split (define partition boundaries before loading data) to avoid post-load splits.

**4. Monitor LSM compaction lag.** Cassandra's `nodetool compactionstats` shows pending compactions. A large pending queue means writes are outpacing compaction, increasing space amplification and degrading read performance.

**5. For consistent hashing, monitor token rebalancing operations.** Adding/removing a node should move O(1/N) of data. If a rebalancing operation moves much more than expected, check for virtual node misconfiguration or token collision.

---

## Checkpoint

**Q1.** Why does adding a node to a naive `hash(key) % N` scheme require moving ~(N-1)/N of all keys?

**A1.** When N increases to N+1, every key's `hash(key) % N` result potentially changes. The probability that `hash(k) % (N+1) == hash(k) % N` is approximately 1/(N+1), so about N/(N+1) ≈ (N-1)/N of keys map to different nodes. For a 10→11 node migration, ~90% of data moves.

**Q2.** A Cassandra cluster has 3 physical nodes with V=256 vnodes each. How many total tokens (virtual node positions) are on the ring?

**A2.** 3 nodes × 256 vnodes = 768 tokens on the ring.

**Q3.** Your Cassandra table uses `user_id` as the partition key, but one user (ID: 1) generates 500 write operations/second while others average 50/sec. What approach can mitigate this hot spot?

**A3.** Write sharding: append a shard suffix to the partition key: `{user_id}_{random(0, 9)}`. This distributes writes across 10 partitions instead of one. Reads must now query all 10 shards and merge results. Alternatively, the application can cache this user's data in an L1 cache (Redis/Memcached) to absorb read hot spots.

**Q4.** What is the difference between write amplification in an LSM tree vs a B-tree, and which is better for an SSD with write endurance concerns?

**A4.** LSM write amplification is typically 10–50× (data is rewritten at each compaction level). B-tree write amplification is O(log N) for in-place updates (~10× in typical workloads). For SSD write endurance (SSDs have limited write cycles per cell), B-trees have lower write amplification and are preferable. However, LSM writes are always sequential (better for SSD performance) while B-tree writes are random. Modern NVMe SSDs handle random writes well, so B-trees are increasingly competitive.

**Q5.** Why is a time-based partition key (e.g., `created_at` truncated to the hour) problematic for write-heavy time-series workloads?

**A5.** All new writes go to the partition for the current hour. That partition receives 100% of writes until the hour changes. The partition is a hot spot, while all older partitions are cold (read-only). This is the "last range" problem. Mitigation: use `(bucket=hash(entity_id) % K, hour)` as a composite partition key to spread writes across K buckets while preserving time ordering within each bucket.

---

➡ Next: **Module 09 — Streaming and Exactly-Once Semantics** — how Kafka, Flink, and stream processors guarantee exactly-once delivery in a distributed world.
