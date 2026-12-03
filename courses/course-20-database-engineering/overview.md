# Database Engineering (Complete) — Learning Path & Syllabus

> **Difficulty:** Advanced → Insane  
> **Estimated time:** 24–32 h  
> **Prerequisites:** SQL + one database (Course 18 helps), Transactions & indexing basics  
> **Topics:** databases, storage-engines, transactions, replication, sharding, distributed-systems

---

## About This Course

A vendor-agnostic deep dive into how databases actually work: storage engines (B-tree vs LSM-tree), page layout & buffer pools, indexing internals, the ACID model & isolation anomalies, concurrency control (2PL, MVCC, OCC), write-ahead logging & crash recovery, query execution & optimization, replication (sync/async, leader-follower, multi-leader, quorum), partitioning & sharding, distributed consensus (Raft) & CAP/PACELC, and choosing among SQL / NoSQL / NewSQL / time-series / graph / vector / search engines.

---

## Modules

This course has **7 guided reading modules**. Work through them in order — each ends with a Checkpoint section to test your understanding before moving on.

### Module 01: Storage Engines: B-tree vs LSM-tree

> **Module 01 · Course 20** — Before you can tune a database, pick the right one, or debug bizarre slowdowns, you need a mental model of what actually happens when a row becomes bytes on a spinning disk or an NVMe block device. This module builds that model from the page up, then shows exactly why two dominant storage engine families make opposite tradeoffs — and how to exploit that knowledge in production.

### Module 02: Buffer Pool, WAL & Crash Recovery

> **Module 02 · Course 20** — Your database can lose power at any instant. Yet when it comes back up, every committed transaction must be visible and every uncommitted one must be gone. This guarantee is not magic — it is a combination of three interlocking subsystems: the buffer pool (what's in memory), the write-ahead log (the durable audit trail), and the ARIES recovery algorithm (the replay procedure). Understand these three and you will never again be mystified by "how does Postgres recover?" or lose sleep over `fsync`.

### Module 03: The Transaction Model: ACID & Isolation

> **Module 03 · Course 20** — "Transaction" is one of those words engineers use confidently until someone asks them to define it precisely. This module fixes that. ACID is not a vague aspiration — each letter has a precise, testable meaning. The isolation anomalies are not edge cases for database nerds — they are real bugs that will silently corrupt your data and only surface in production under load. After this module you will be able to look at any race condition, name the anomaly, and state which isolation level prevents it.

### Module 04: Concurrency Control

> **Module 04 · Course 20** — Module 03 defined what "correct concurrent execution" means — the anomalies and isolation levels. This module explains the *machinery* that enforces those guarantees. There are two dominant families: lock-based (2PL) and version-based (MVCC). Every production database uses one or a hybrid of both. After this module you will be able to read a deadlock graph, explain why Postgres VACUUM exists, tune lock granularity, and diagnose a long-transaction version bloat incident.

### Module 05: Query Processing & Optimization

> **Module 05 · Course 20** — The distance between "I know SQL" and "I understand what the database actually does" is the query processing pipeline. This module goes end-to-end: from the moment you press Enter to the row arriving in your client, with a stop at every place the database makes a decision — and every place that decision can be catastrophically wrong.

### Module 06: Replication & Partitioning

> **Module 06 · Course 20** — A single-node database is a single point of failure and a single performance ceiling. Replication moves copies of your data to multiple nodes for durability and read scale. Partitioning moves *slices* of your data across nodes to break the write ceiling. They look similar but solve different problems — and combining them (sharding) introduces the hardest failure modes in distributed data systems.

### Module 07: Distributed Databases

> **Module 07 · Course 20** — When data lives on multiple nodes, the problems that were solved problems on a single machine become unsolved or fundamentally harder: clocks disagree, networks partition, processes crash mid-operation, and no node can know the definitive current state of the world. This module builds the conceptual vocabulary — Raft, CAP, linearizability, 2PC, sagas — and then closes with the practical question you face on every system design: which database engine do you actually pick?

---

## Challenges

This course has **6 hands-on challenges**. Each challenge plants a scenario in your terminal; you investigate and capture the flag.

| # | Challenge | Difficulty | Type | Est. | Points |
|---|-----------|-----------|------|------|--------|
| 1 | Build an LSM Memtable | Hard | verifier | 50 min | 30 pts |
| 2 | Isolation Anomalies — Stop the Lost Update | Hard | verifier | 45 min | 30 pts |
| 3 | Write-Ahead Log — Crash Recovery | Hard | verifier | 50 min | 30 pts |
| 4 | Hash Join | Medium | verifier | 40 min | 25 pts |
| 5 | Consistent Hashing with Virtual Nodes | Hard | verifier | 55 min | 30 pts |
| 6 | Raft Leader Election | Hard | verifier | 70 min | 35 pts |

### Challenge Objectives

**1. Build an LSM Memtable:** Implement a tiny LSM memtable with flush-to-SSTable and a get() that searches memtable then newest-to-oldest SSTables, honouring tombstones for deletes.
**2. Isolation Anomalies — Stop the Lost Update:** Fix a lost-update race in a Python deposit function by adding SELECT ... FOR UPDATE row-level locking against a live Postgres instance.
**3. Write-Ahead Log — Crash Recovery:** Add a write-ahead log to a skeleton key-value store so that operations survive a simulated crash: append each op to the log before applying it, then replay the log on restart to recover state.
**4. Hash Join:** Implement a hash join (build phase on the smaller relation, probe phase) returning merged rows for every matching pair; handle duplicate keys on both sides.
**5. Consistent Hashing with Virtual Nodes:** Implement a consistent-hash ring with virtual nodes supporting add_node, remove_node, and get_node; prove that adding or removing one node remaps at most ~2x the optimal fraction of keys.
**6. Raft Leader Election:** Implement the Raft leader-election state machine (follower/candidate/leader, terms, votes, majority) over an injectable clock/messaging harness; prove exactly one leader per term and that a higher term always supersedes.

---

## Suggested Learning Order

```
Module 1: Storage Engines: B-tree vs LSM-tree
  ↓
Module 2: Buffer Pool, WAL & Crash Recovery
  ↓
Module 3: The Transaction Model: ACID & Isolation
  ↓
Module 4: Concurrency Control
  ↓
Module 5: Query Processing & Optimization
  ↓
Module 6: Replication & Partitioning
  ↓
Module 7: Distributed Databases
  ↓
Challenge 1: Build an LSM Memtable
  ↓
Challenge 2: Isolation Anomalies — Stop the Lost Update
  ↓
Challenge 3: Write-Ahead Log — Crash Recovery
  ↓
Challenge 4: Hash Join
  ↓
Challenge 5: Consistent Hashing with Virtual Nodes
  ↓
Challenge 6: Raft Leader Election
```

> **Track your progress** using the platform — solved challenges show a checkmark on the course page, and each module page shows "Module X of Y" so you always know where you are.
