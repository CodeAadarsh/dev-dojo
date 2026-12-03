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

## Debugging Storage Hierarchy

This module's failure modes span hardware configuration, OS I/O settings, and WAL durability guarantees.

| Symptom | Likely cause | Fix |
|---|---|---|
| Write latency spikes after stable baseline | Checkpoint flushing dirty pages synchronously in a burst | Set `checkpoint_completion_target = 0.9` to spread I/O over the interval |
| `O_DIRECT` write fails with `EINVAL` | Write buffer not 512-byte aligned | Align all O_DIRECT buffers to 4096 bytes; use `posix_memalign` |
| System appears fast under load but data lost on restart | `fsync` disabled or write cache unflushed | Verify `fsync = on` in Postgres; confirm storage does not lie about durable writes |
| NVMe shows high `await` with low `%util` | I/O queue depth too low; device underutilized | Increase `iodepth` in fio; tune `io_uring` or `libaio` queue depth |
| PostgreSQL slower than InnoDB on the same hardware for large scans | Double caching (shared_buffers + page cache) with large shared_buffers starving OS cache | Reduce `shared_buffers` to 25% of RAM; set `effective_cache_size` to 75% |
| Random read latency 10–100× higher than fio baseline | Buffer pool cold after restart; every read is a device miss | Run a warm-up workload for 5–10 minutes before measuring |
| `fsync` returns quickly but data lost on power failure | Storage device reporting fsync complete before stable media (SSD write cache lie) | Use battery-backed write cache or cloud block storage with guaranteed durability |

### Diagnose each

```bash
# Check if fsync is completing slowly on Postgres
strace -e trace=fsync,fdatasync -p $(pgrep -f "postgres.*checkpointer") 2>&1 | head -20

# Measure page cache pressure
cat /proc/meminfo | grep -E 'Cached|Buffers|MemAvailable'

# Monitor I/O at the device level during a workload
iostat -x 1 10 /dev/nvme0n1

# Check if O_DIRECT is active for Postgres data files
lsof -p $(pgrep postgres | head -1) 2>/dev/null | grep -E 'REG|BLK' | head -10
```

## Checkpoint

You're ready for the next module when you can, without looking anything up:

1. State the typical random read latency for NVMe SSD vs. DRAM and explain why this ratio is the primary driver of buffer pool design.
2. Describe what the Linux page cache does and explain why databases like MySQL InnoDB bypass it with `O_DIRECT`.
3. Explain the WAL protocol in three steps and state which ACID property each step enforces.
4. Distinguish `fsync()` from `fdatasync()` and state when you would prefer each in a database context.
5. Explain what a torn write is, describe the scenario that produces one, and explain how PostgreSQL's `full_page_writes` prevents corruption.
6. Describe how PostgreSQL and InnoDB differ in their use of the undo log during crash recovery.
7. Walk through the PostgreSQL crash recovery redo phase: what it reads, what it replays, and when it stops.
8. Explain why allocating 80% of RAM to `shared_buffers` can hurt performance on sequential scans.

➡ Next: Module 2 — B-Tree Internals: Structure, Splits, and Index Scans
