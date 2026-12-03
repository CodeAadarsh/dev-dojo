# Database Storage Engines & Internals — Learning Path & Syllabus

> **Difficulty:** Advanced  
> **Estimated time:** 20–28 h  
> **Prerequisites:** Course 20 (Database Engineering), Comfort with SQL and basic index concepts, Linux command line, Basic Python for local challenges  
> **Topics:** databases, storage, b-tree, lsm, mvcc, internals, rocksdb, postgres, wal, compaction

---

## About This Course

Go below the SQL layer and understand how databases actually store, retrieve, and durably commit data. This course dissects B-Tree and LSM-Tree index structures, Write-Ahead Logging, MVCC snapshot isolation, buffer pool management, and compaction strategies — with real numbers, real failure modes, and hands-on challenges that force you to operate these mechanisms directly. By the end you will be able to reason about write amplification, read amplification, dead tuple bloat, crash recovery, and buffer hit rates as a practitioner, not just someone who memorised definitions.

---

## Modules

This course has **8 guided reading modules**. Work through them in order — each ends with a Checkpoint section to test your understanding before moving on.

### Module 01: Module 1 — Storage Hierarchy: Latency, Page Cache, and Durability


### Module 02: Module 2 — B-Tree Internals: Structure, Splits, and Index Scans


### Module 03: Module 3 — LSM-Tree & RocksDB: Write-Optimised Storage


### Module 04: Module 4 — Write-Ahead Log: Format, Checkpoint, and Crash Recovery


### Module 05: Module 5 — MVCC: Snapshot Isolation, Row Versions, and VACUUM


### Module 06: Module 6 — Buffer Pool Management: LRU, Dirty Pages, and PostgreSQL Tuning


### Module 07: Module 7 — Compaction Strategies: The RocksDB Tradeoff Triangle


### Module 08: Module 8 — Storage Engine Benchmarking: sysbench, pgbench, fio, and iostat


---

## Challenges

This course has **8 hands-on challenges**. Each challenge plants a scenario in your terminal; you investigate and capture the flag.

| # | Challenge | Difficulty | Type | Est. | Points |
|---|-----------|-----------|------|------|--------|
| 1 | B-Tree Page Split | Hard | verifier | 45 min | 100 pts |
| 2 | LSM Write Amplification | Hard | verifier | 50 min | 100 pts |
| 3 | WAL Crash Recovery | Insane | verifier | 60 min | 200 pts |
| 4 | MVCC Dead Tuple Bloat | Hard | verifier | 45 min | 100 pts |
| 5 | RocksDB Compaction Tuning | Insane | verifier | 60 min | 200 pts |
| 6 | Buffer Pool Hit Rate | Medium | verifier | 35 min | 75 pts |
| 7 | Index-Only Scan | Hard | verifier | 40 min | 100 pts |
| 8 | WAL Archiving & PITR | Insane | verifier | 75 min | 200 pts |

### Challenge Objectives

**1. B-Tree Page Split:** Trigger an exact page split in a local B-Tree simulator by inserting the correct number of keys, then identify the split key that propagates to the parent node.
**2. LSM Write Amplification:** Measure the actual write amplification factor of a local LSM-Tree simulator under a leveled compaction workload, then verify your measurement is correct.
**3. WAL Crash Recovery:** A PostgreSQL pod was killed mid-transaction. Apply WAL replay to recover the committed transactions and verify the correct row count is present after recovery.
**4. MVCC Dead Tuple Bloat:** Identify dead tuple bloat on a heavily-updated PostgreSQL table using pg_stat_all_tables, then run VACUUM ANALYZE to remove the dead tuples and reduce n_dead_tup to zero.
**5. RocksDB Compaction Tuning:** Tune an LSM simulator's compaction strategy to reduce space amplification below 1.5x by adjusting level sizes and compaction triggers.
**6. Buffer Pool Hit Rate:** Tune PostgreSQL's shared_buffers and effective_cache_size to achieve a buffer hit rate above 99% for a read-heavy workload.
**7. Index-Only Scan:** Create a covering index that enables PostgreSQL to serve a query via an IndexOnlyScan, eliminating all heap page fetches for the query.
**8. WAL Archiving & PITR:** Configure WAL archiving on a PostgreSQL instance and perform point-in-time recovery to restore the database to a specific timestamp, verifying only the correct data is present.

---

## Suggested Learning Order

```
Module 1: Module 1 — Storage Hierarchy: Latency, Page Cache, and Durability
  ↓
Module 2: Module 2 — B-Tree Internals: Structure, Splits, and Index Scans
  ↓
Module 3: Module 3 — LSM-Tree & RocksDB: Write-Optimised Storage
  ↓
Module 4: Module 4 — Write-Ahead Log: Format, Checkpoint, and Crash Recovery
  ↓
Module 5: Module 5 — MVCC: Snapshot Isolation, Row Versions, and VACUUM
  ↓
Module 6: Module 6 — Buffer Pool Management: LRU, Dirty Pages, and PostgreSQL Tuning
  ↓
Module 7: Module 7 — Compaction Strategies: The RocksDB Tradeoff Triangle
  ↓
Module 8: Module 8 — Storage Engine Benchmarking: sysbench, pgbench, fio, and iostat
  ↓
Challenge 1: B-Tree Page Split
  ↓
Challenge 2: LSM Write Amplification
  ↓
Challenge 3: WAL Crash Recovery
  ↓
Challenge 4: MVCC Dead Tuple Bloat
  ↓
Challenge 5: RocksDB Compaction Tuning
  ↓
Challenge 6: Buffer Pool Hit Rate
  ↓
Challenge 7: Index-Only Scan
  ↓
Challenge 8: WAL Archiving & PITR
```

> **Track your progress** using the platform — solved challenges show a checkmark on the course page, and each module page shows "Module X of Y" so you always know where you are.
