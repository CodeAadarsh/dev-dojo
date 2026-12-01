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
