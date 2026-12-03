# PostgreSQL: Internals & Practice — Learning Path & Syllabus

> **Difficulty:** Advanced  
> **Estimated time:** 20–28 h  
> **Prerequisites:** SQL basics, Docker (challenges spin up a local Postgres), psql or a Postgres client  
> **Topics:** postgresql, sql, databases, mvcc, indexing, performance

---

## About This Course

PostgreSQL from the inside out and the hands-on down: MVCC & tuple visibility, the WAL, shared buffers & the background writer, VACUUM/autovacuum & bloat, the query planner & EXPLAIN ANALYZE, index types (B-tree/GIN/GiST/BRIN/Hash), TOAST, transactions & isolation levels, partitioning, replication & logical decoding, connection pooling, and real performance tuning — every topic paired with a runnable exercise against a local Postgres.

---

## Modules

This course has **7 guided reading modules**. Work through them in order — each ends with a Checkpoint section to test your understanding before moving on.

### Module 01: PostgreSQL Architecture & Processes

> **Module 01 · Course 18** — Most engineers treat Postgres as a black box: send SQL, receive rows. That model breaks the first time you hit "too many connections", see a checkpoint I/O spike flatten your application, or can't explain why `pg_cancel_backend` does nothing. This module opens the box and walks through every moving part.

### Module 02: MVCC & Transactions

> **Module 02 · Course 18** — Postgres never blocks a reader with a writer or a writer with a reader. That guarantee comes entirely from MVCC. Understanding it at the tuple level — not just the isolation-level API — is what separates engineers who write correct concurrent code from those who introduce silent data corruption under load.

### Module 03: Storage: Pages, TOAST & HOT

> **Module 03 · Course 18** — MVCC explains *what* Postgres stores; this module explains *where* it stores it and *how* those storage decisions affect query performance, update throughput, and operational cost. The 8 KB page, the TOAST threshold, fillfactor, and HOT updates are not tuning knobs you can safely ignore — they're the difference between a table that VACUUM finishes in seconds and one that bloats to ten times its logical size.

### Module 04: WAL, Recovery & Replication

> **Module 04 · Course 18** — The write-ahead log is the single most consequential data structure in PostgreSQL. Durability, crash recovery, point-in-time restore, streaming replication, and logical decoding all depend on it. Getting WAL wrong in production means data loss or unrecoverable downtime. This module explains how WAL works from the record level upward, and what every senior engineer should know before touching `wal_level`, `synchronous_commit`, or replication slots in production.

### Module 05: Indexes, Deeply

> **Module 05 · Course 18** — An index is a data structure that trades write overhead and storage for faster reads. That's the bumper-sticker. This module goes deep: how each index type organises its pages internally, when the planner chooses one (or refuses to), how to design multicolumn and covering indexes, and how to detect and fix index bloat before it silently slows your cluster.

### Module 06: The Planner & EXPLAIN ANALYZE

> **Module 06 · Course 18** — The query planner is the part of Postgres that decides *how* to answer your SQL. It chooses scan types, join algorithms, and execution order — and it gets this right the vast majority of the time. When it doesn't, the resulting plan can be 100–10,000x slower than the optimal one. This module teaches you to read `EXPLAIN ANALYZE` output fluently, understand the cost model that drives plan decisions, and diagnose and fix the four most common planning failures.

### Module 07: Operations & Tuning

> **Module 07 · Course 18** — Running Postgres in production means more than getting queries right. It means understanding the maintenance machinery that keeps the storage engine healthy (VACUUM), the connection management that keeps the process count from killing you (PgBouncer), the partitioning that keeps large tables from becoming a liability, and the handful of configuration parameters that determine whether your instance handles 500 QPS smoothly or OOM-panics at 200. This module covers all of it — internals first, practical tuning second.

---

## Challenges

This course has **6 hands-on challenges**. Each challenge plants a scenario in your terminal; you investigate and capture the flag.

| # | Challenge | Difficulty | Type | Est. | Points |
|---|-----------|-----------|------|------|--------|
| 1 | Index the Slow Query | Medium | verifier | 25 min | 20 pts |
| 2 | Isolation Anomaly — Prevent the Lost Update | Hard | verifier | 40 min | 30 pts |
| 3 | Partition a Table by Month | Hard | verifier | 35 min | 25 pts |
| 4 | VACUUM the Bloat | Hard | verifier | 40 min | 25 pts |
| 5 | JSONB + GIN: Index the Document | Medium | verifier | 30 min | 20 pts |
| 6 | Tune the Plan | Hard | verifier | 45 min | 30 pts |

### Challenge Objectives

**1. Index the Slow Query:** A full sequential scan is hammering a per-user orders query; add the right index so the planner switches to an Index Scan and the verifier confirms it via EXPLAIN (FORMAT JSON).
**2. Isolation Anomaly — Prevent the Lost Update:** Two concurrent transactions silently clobber each other's writes; fix the read-modify-write pattern so both additions serialize correctly under a concurrent load test.
**3. Partition a Table by Month:** Convert a monolithic events table to declarative RANGE partitioning by month with at least two partitions; inserts must route to the correct child partition automatically.
**4. VACUUM the Bloat:** Diagnose dead-tuple bloat caused by heavy UPDATE and DELETE churn, then run the right VACUUM to reclaim dead space and prove the cleanup with live pg_stat_user_tables data.
**5. JSONB + GIN: Index the Document:** Add a GIN index to a JSONB column and write a containment query (@>) that uses it — proved by verifying both the index exists and EXPLAIN shows a Bitmap Index Scan.
**6. Tune the Plan:** Fix a bad query plan caused by stale statistics and a missing index: run ANALYZE and add a B-tree index so the planner switches from a sequential scan to an efficient index scan on a 200 000-row table.

---

## Suggested Learning Order

```
Module 1: PostgreSQL Architecture & Processes
  ↓
Module 2: MVCC & Transactions
  ↓
Module 3: Storage: Pages, TOAST & HOT
  ↓
Module 4: WAL, Recovery & Replication
  ↓
Module 5: Indexes, Deeply
  ↓
Module 6: The Planner & EXPLAIN ANALYZE
  ↓
Module 7: Operations & Tuning
  ↓
Challenge 1: Index the Slow Query
  ↓
Challenge 2: Isolation Anomaly — Prevent the Lost Update
  ↓
Challenge 3: Partition a Table by Month
  ↓
Challenge 4: VACUUM the Bloat
  ↓
Challenge 5: JSONB + GIN: Index the Document
  ↓
Challenge 6: Tune the Plan
```

> **Track your progress** using the platform — solved challenges show a checkmark on the course page, and each module page shows "Module X of Y" so you always know where you are.
