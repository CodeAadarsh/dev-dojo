# Module 1 — Storage Hierarchy: Latency, Page Cache, and Durability

## The Numbers You Must Know

Every performance decision in database engineering starts with the hardware latency table. These are typical values for modern systems (2024):

| Medium | Random Read Latency | Sequential Throughput |
|---|---|---|
| L1 cache | ~0.5 ns | — |
| L2 cache | ~5 ns | — |
| RAM (DRAM) | ~60–100 ns | ~25 GB/s |
| NVMe SSD (PCIe 4.0) | ~70–100 µs | ~7 GB/s |
| SATA SSD | ~200–500 µs | ~550 MB/s |
| 7200 RPM HDD | ~4–10 ms | ~150 MB/s |

The critical insight: an NVMe random read is roughly 1000× slower than a DRAM access and 100× faster than a spinning disk random seek. This gap drives every design choice from buffer pools to LSM-Tree compaction.

## The Page Cache

The Linux kernel maintains a **page cache** in RAM that absorbs reads and batches writes. When a process reads a file, the kernel:

1. Checks if the page (usually 4 KB) is already in cache.
2. On a cache hit: returns data from RAM at ~100 ns.
3. On a cache miss: issues a read to the storage device, waits, populates the cache, then returns.

For databases this is both a gift and a trap. PostgreSQL's `shared_buffers` is a second-level cache sitting above the page cache. A read goes: shared_buffers → page cache → device. This double-caching makes `effective_cache_size` a hint to the query planner about total cached data, not an allocation.

### O_DIRECT: Bypassing the Page Cache

Some databases (MySQL InnoDB, io_uring users) open data files with `O_DIRECT` to bypass the page cache entirely and issue reads/writes directly to the device. Reasons:

- Avoid double caching (the DB has its own buffer pool — why waste RAM on the OS doing the same).
- Get predictable latency — the page cache eviction policy (LRU-approximate) can evict hot DB pages under memory pressure.
- Enable the DB to control read-ahead and write ordering precisely.

Downside: you must do your own buffering. Unbuffered writes with O_DIRECT require 512-byte aligned I/O.

PostgreSQL does *not* use O_DIRECT by default (as of PG 16). It relies on the page cache to absorb re-reads of the same 8 KB pages not in `shared_buffers`. This is a deliberate tradeoff: simplicity and portability over raw I/O control.

## fsync and Durability

A `write()` syscall puts data into the page cache. The kernel may flush it to disk lazily — seconds or minutes later. If the machine crashes before the flush, data is lost.

`fsync()` forces all dirty pages for a file descriptor to reach durable storage. The drive's firmware confirms that the data is on stable media (or in the drive's own battery-backed cache). Only after `fsync()` returns can a database declare a transaction durable.

```
write() → page cache (RAM) → kernel writeback → disk
fsync() → guarantees data is on stable media before returning
```

The performance cost is severe: a single `fsync()` on a SATA SSD can take 0.5–5 ms if the write cache is full. This is why databases batch many transactions into a single `fsync()` via **group commit**.

### fdatasync vs fsync

`fdatasync()` is `fsync()` minus the metadata update (atime, mtime). For WAL writes where you don't care about file metadata, `fdatasync()` is slightly faster.

## Write-Ahead Log (WAL)

The WAL (also called a redo log) solves the **torn write** problem: a crash in the middle of updating a B-Tree page (which may span multiple disk blocks) leaves the page in a corrupt intermediate state.

The WAL protocol is:
1. Before modifying any data page, append a log record describing the change to the WAL file and `fsync()` it.
2. Modify the in-memory data page (this is now "dirty").
3. At checkpoint time, flush dirty data pages to their home location.

If a crash occurs between steps 2 and 3, the WAL contains the full record of what was intended. On recovery:
- **Redo phase**: replay all WAL records from the last checkpoint forward, re-applying changes.
- If a transaction's commit record is in the WAL, it is re-applied — the transaction is recovered.
- If no commit record exists, the transaction is rolled back (undo phase in InnoDB, ignored in Postgres MVCC).

### WAL in PostgreSQL vs InnoDB

**PostgreSQL WAL:**
- Stored in `pg_wal/` (formerly `pg_xlog/`).
- 16 MB segment files by default (`wal_segment_size`).
- Records are physical (page-level diffs) or logical (for replication).
- Recovery: redo-only. PG uses MVCC, so there is nothing to undo — old row versions remain visible to in-flight transactions until VACUUM removes them.
- WAL archiving enables PITR (point-in-time recovery).

**MySQL InnoDB redo log:**
- Circular redo log files (`ib_logfile0`, `ib_logfile1`, replaced by a single innodb_redo directory in MySQL 8.0.30+).
- Also maintains an **undo log** in the system tablespace or dedicated undo tablespaces.
- Recovery uses both redo (re-apply committed changes) and undo (roll back incomplete transactions).
- The undo log is also the MVCC version store, unlike Postgres which stores old versions inline in heap pages.

## Key Takeaways

- NVMe ≠ free. Even NVMe adds 70–100 µs per random access; buffer pools exist to avoid these.
- The page cache is your friend for reads, but `fsync()` is required for durability — batching fsyncs is a primary throughput lever.
- O_DIRECT trades OS simplicity for control; most OLTP databases benefit from managing their own buffer pools.
- WAL is the foundation of crash recovery. Understand redo vs undo before touching InnoDB tuning or Postgres recovery config.
