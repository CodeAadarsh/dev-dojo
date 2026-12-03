# Module 3 — LSM-Tree & RocksDB: Write-Optimised Storage

## Why LSM-Tree Exists

B-Trees have a fundamental problem for write-heavy workloads: every write involves a random write to an on-disk page. Even with WAL (sequential), the actual data page update is random I/O. On HDDs, random writes are 100× slower than sequential. On NVMe, the gap is smaller but still significant, and the constant page splits produce heavy write amplification under random key inserts.

The **Log-Structured Merge-Tree (LSM-Tree)** trades random writes for sequential writes, paying the cost with read amplification and periodic compaction (sequential rewrites of data).

## LSM Architecture: memtable → L0 → Lk

```
Write path:
  user write → WAL (sequential) → memtable (in-memory sorted structure)
                                        ↓ (when memtable full, ~64 MB)
                               L0 SSTable files (sorted string tables on disk)
                                        ↓ (compaction)
                               L1 → L2 → ... Lk SSTables
```

### Memtable

An in-memory sorted data structure (usually a skip list or red-black tree in RocksDB). All writes go here first (after WAL). A read checks the memtable before going to disk — a memtable hit costs zero disk I/O.

When the memtable exceeds its size limit, it becomes **immutable** and is flushed to L0 as an SSTable. A new empty memtable accepts further writes.

### SSTable (Sorted String Table)

An SSTable is an immutable, sorted file on disk. It contains:
- **Data blocks**: key-value pairs sorted by key (variable-length entries).
- **Index block**: sparse index mapping key → data block offset (one entry per data block).
- **Bloom filter block**: a probabilistic filter per SSTable, used to quickly determine if a key *might* exist in this file.
- **Footer**: pointers to index block, filter block, metadata.

SSTables are written sequentially, never modified in place — immutability is the LSM's core guarantee.

### L0 and the Merge Problem

L0 files are freshly flushed memtables. They are **not key-disjoint** — multiple L0 files can contain the same key (the later one is the current version). A read in L0 may need to check every file.

Levels L1 and above maintain the **key-disjoint invariant**: each key exists in at most one SSTable per level. This is enforced by compaction.

## Bloom Filters

A bloom filter is a bit array + k hash functions. To add a key: hash it k times, set those k bits. To query: hash k times, check those k bits — if any is 0, the key is definitely absent; if all are 1, the key is probably present (false positive possible, false negative impossible).

RocksDB default: 10 bits per key → ~1% false positive rate. The filter lives in the block cache and costs ~1.2 bytes per key in memory.

Impact: a point lookup for a non-existent key touches zero disk files (all bloom filters say "absent"). Without bloom filters, a point lookup scans every SSTable across every level — O(levels × files_per_level).

## Block Cache

RocksDB's **block cache** is an LRU cache of uncompressed data blocks. When a read decompresses a 4 KB data block from an SSTable, the block is placed in the cache. Subsequent reads for keys in the same block serve from RAM.

Typical production setting: block cache = 30–60% of available RAM. The bloom filter cache sits separately but is also held in memory.

## Compaction: Leveled vs Size-Tiered

### Leveled Compaction (default RocksDB for L1+)

Each level Li has a size budget. When Li exceeds budget, compaction picks one SSTable from Li and all overlapping SSTables from Li+1, merges them (merge-sort), and writes new SSTables to Li+1. Old files are deleted.

Result: at each level beyond L0, every key appears exactly once. Range scans are efficient (at most one SSTable per level). Write amplification is higher (each byte gets rewritten ~level_ratio times per level traversal).

Typical amplification: **10–30× write amplification** (bytes written to storage per byte written by application).

### Size-Tiered Compaction (Cassandra default, RocksDB FIFO/Universal)

When a level has N similarly-sized SSTables, merge them all into one larger SSTable. No key-disjoint invariant at any level.

Result: lower write amplification (~10×), but higher space amplification (multiple copies of a key exist across SSTables) and higher read amplification (a point lookup may check all tiers). Read latency is worse; bloom filters are critical.

## Write Stall

RocksDB applies backpressure when the system cannot keep up with incoming writes:

1. **Soft stall**: too many L0 files (`level0_slowdown_writes_trigger` default 20). Writes are throttled.
2. **Hard stall**: even more L0 files (`level0_stop_writes_trigger` default 36) or memtable full. Writes block until compaction catches up.

Write stall is a signal that your write rate exceeds compaction throughput. Tuning levers: increase compaction threads, increase L0 trigger thresholds (at the cost of worse read latency), or reduce write rate.

## LSM vs B-Tree Tradeoffs

| Dimension | B-Tree | LSM-Tree |
|---|---|---|
| Write amplification | 2–10× | 10–30× (leveled), 3–10× (tiered) |
| Read amplification | 1–2 (index lookup) | 2–20 (depends on level count + bloom filter hit rate) |
| Space amplification | 1.1–1.3× | 1.1–3× (tiered much worse) |
| Random write performance | Medium | High |
| Sequential scan performance | High | High |
| Point lookup (key exists) | O(log N) | O(1) with good bloom filter + cache |
| Point lookup (key absent) | O(log N) | O(1) with bloom filters |
| Operational complexity | Low | High (compaction tuning) |

**Choose LSM** when: write throughput dominates, the working set is write-once-read-rarely (time-series, event logs, Cassandra, TiKV, FoundationDB).

**Choose B-Tree** when: read-heavy OLTP, complex queries, existing ecosystem (Postgres, MySQL, SQLite).

RocksDB is used as the storage engine for: TiKV (TiDB), MyRocks (MySQL), Pebble (CockroachDB), LevelDB derivatives, Kafka's log compaction segment format.

## Debugging LSM-Tree & RocksDB

Failures here are dominated by compaction backlog, bloom filter misconfiguration, and write stalls.

| Symptom | Likely cause | Fix |
|---|---|---|
| Write throughput drops sharply and recovers in bursts | Write stall: L0 file count hit `level0_slowdown_writes_trigger` | Increase `max_background_compactions`; tune `level0_slowdown_writes_trigger` upward |
| Point lookup latency high for absent keys | Bloom filter disabled or bits-per-key too low | Enable bloom filter per column family; set `bits_per_key = 10` |
| Disk usage 2–3× data size after heavy writes | STCS space amplification or compaction backlog | Switch to leveled compaction; pre-provision 2× disk for STCS workloads |
| Read latency degrades after many small inserts | L0 file accumulation; compaction cannot keep up | Monitor `rocksdb.num-files-at-level0`; add compaction threads |
| RocksDB process OOM during compaction | Block cache + memtable limits too large for available RAM | Set explicit `max_write_buffer_size` and `block_cache_size`; limit total memory |
| Writes succeed but data missing after restart | WAL disabled (`wal_disabled = true`) in options | Re-enable WAL; verify `options.wal_dir` is on a durable path |
| Compaction I/O saturates disk and starves foreground reads | Compaction running at full device bandwidth | Configure `rate_limiter` in RocksDB options to cap compaction bytes/sec |

### Diagnose each

```bash
# Monitor RocksDB compaction stats from the log
grep -E "Compaction|Write stall|num-files-at-level|WA" /var/log/rocksdb/LOG | tail -40

# Monitor compaction I/O signature: wkB/s spike = compaction in progress
iostat -x 2 30 /dev/nvme0n1 | awk '/nvme0n1/ {print strftime("%T"), "r="$7"kB/s", "w="$8"kB/s", "util="$9"%"}'

# Check bloom filter hit ratio via RocksDB statistics API
# In a RocksDB-backed system (e.g. TiKV via Prometheus):
# rocksdb_bloom_filter_useful_total / rocksdb_bloom_filter_prefix_checked_total
```

## Checkpoint

You're ready for the next module when you can, without looking anything up:

1. Explain the LSM write path in order: what happens before data reaches an SSTable on disk, and what guarantees durability before the memtable is flushed.
2. Describe the four sections of an SSTable file and explain why SSTables are immutable.
3. Explain the key-disjoint invariant and state which LSM levels enforce it in RocksDB's leveled compaction.
4. State the write amplification tradeoff between leveled and size-tiered compaction and name a real-world system using each.
5. Describe how a bloom filter prevents unnecessary disk reads for point lookups on absent keys and state the false-positive rate at 10 bits per key.
6. Explain what a write stall is in RocksDB, state what triggers the soft and hard thresholds, and describe how to resolve one operationally.
7. Compare LSM-Tree and B-Tree read amplification for a point lookup where the key exists vs. does not exist.
8. Name three production databases that use RocksDB as their underlying storage engine.

➡ Next: Module 4 — Write-Ahead Log: Format, Checkpoint, and Crash Recovery
