# Module 5 — MVCC: Snapshot Isolation, Row Versions, and VACUUM

## What Is MVCC?

**Multi-Version Concurrency Control (MVCC)** is a technique where the database maintains multiple versions of a row simultaneously, allowing readers to see a consistent snapshot of data without blocking writers and vice versa.

The key promise: **readers never block writers; writers never block readers.**

This is achieved by never updating a row in place. Instead:
- An UPDATE logically inserts a new row version and marks the old version as deleted (by recording which transaction deleted it).
- A DELETE marks the row version as deleted.
- A SELECT sees only row versions that were committed before the transaction's snapshot timestamp.

## Transaction IDs and Snapshots

In PostgreSQL, every transaction gets a **transaction ID (XID)** — a 32-bit integer incremented from a global counter. (XID wraparound is a real operational concern in busy databases — `vacuum_multixact_freeze_min_age` and regular VACUUM prevent it.)

Each row in a Postgres heap page has two system columns:
- `xmin`: the XID of the transaction that inserted (created) this row version.
- `xmax`: the XID of the transaction that deleted (or updated — which is insert + delete) this row version. 0 means not deleted.

A transaction's **snapshot** captures: the XID of the current transaction, and the set of XIDs that are in-progress at snapshot time. A row version is visible to a snapshot if:
1. `xmin` is committed and `xmin` < snapshot's XID, and
2. `xmax` is either 0, or not committed as of the snapshot.

This logic is applied for every row access — it is the core of `HeapTupleSatisfiesMVCC` in the Postgres source.

## Isolation Levels Under MVCC

### Read Committed (default in Postgres and MySQL)

A new snapshot is taken at the start of each **statement** within a transaction. Consequence: a transaction can see different data for two separate queries if another transaction commits between them (non-repeatable read).

```sql
-- Transaction A
BEGIN;
SELECT balance FROM accounts WHERE id = 1;  -- sees $100
-- Transaction B commits: UPDATE accounts SET balance = 200 WHERE id = 1;
SELECT balance FROM accounts WHERE id = 1;  -- now sees $200 (new snapshot!)
COMMIT;
```

### Repeatable Read (snapshot isolation in Postgres)

A snapshot is taken at the start of the **transaction** (first statement in Postgres). All queries within the transaction see the same consistent view, regardless of concurrent commits.

Postgres's Repeatable Read is actually **Snapshot Isolation** — stronger than the SQL standard requires. It prevents phantom reads by design (the snapshot is fixed). It does NOT prevent write skew (two transactions reading and updating different rows that have a logical constraint between them).

### Serializable Snapshot Isolation (SSI) in Postgres

`TRANSACTION ISOLATION LEVEL SERIALIZABLE` in Postgres uses SSI — it tracks read-write dependencies between concurrent transactions and aborts one when a serialization anomaly is detected. True serializability with optimistic concurrency. Performance overhead: 10–30% extra CPU for dependency tracking.

## Row Versions and Dead Tuples

Every UPDATE creates a new row version. The old version remains on disk until VACUUM removes it. These old versions are called **dead tuples**.

Dead tuples accumulate because:
- An UPDATE on a 1 M row table that runs every second generates ~86 B dead tuples per day.
- A busy OLTP table (UPDATE-heavy) can have 10–100× more dead tuples than live tuples without VACUUM.

Dead tuples waste disk space, inflate table scans (the engine scans through dead versions before finding live ones), and inflate the visibility map.

## pg_stat_all_tables and Monitoring Bloat

```sql
SELECT
  relname,
  n_live_tup,
  n_dead_tup,
  round(n_dead_tup::numeric / nullif(n_live_tup, 0) * 100, 1) AS dead_pct,
  last_vacuum,
  last_autovacuum
FROM pg_stat_all_tables
WHERE schemaname = 'public'
ORDER BY n_dead_tup DESC;
```

A `dead_pct > 20%` on a hot table indicates autovacuum is not keeping up. Causes:
- `autovacuum_vacuum_scale_factor` too high (default 0.2 = vacuum when 20% of rows are dead).
- `autovacuum_vacuum_cost_delay` too conservative (throttling autovacuum I/O).
- Long-running transactions holding the transaction ID horizon, preventing VACUUM from removing dead tuples that are still potentially visible.

## VACUUM and VACUUM ANALYZE

**VACUUM** marks dead tuple space as reusable. It does not shrink the table file on disk — it just marks the space as available for future inserts/updates. It also updates the **visibility map** (a bitmap with one bit per heap page indicating whether all tuples on the page are visible to all transactions — enables index-only scans and skips index vacuum scans for clean pages).

**VACUUM FULL** rewrites the table entirely, reclaiming disk space. It acquires an exclusive lock and is expensive — only use it when severe bloat exists and a maintenance window is available.

**VACUUM ANALYZE**: runs VACUUM then updates planner statistics (`pg_statistic` table). The planner uses these statistics (column value histograms, most common values, null fractions) to choose join strategies and index vs. sequential scan.

**Autovacuum** runs VACUUM and ANALYZE automatically. Configure it aggressively for high-churn tables:

```
# Per-table storage parameter override
ALTER TABLE events SET (
  autovacuum_vacuum_scale_factor = 0.01,  -- vacuum when 1% rows are dead
  autovacuum_vacuum_cost_delay = 2        -- less throttling
);
```

## XID Wraparound: The 2 Billion Row Limit

Postgres XID is 32 bits: 4 billion possible values. The database uses modular arithmetic where "past" is the 2 billion XIDs behind the current one. If a table is never vacuumed, its `xmin` values become "in the future" after wraparound — Postgres will refuse to boot (or force a VACUUM FREEZE run) to prevent corruption.

`VACUUM FREEZE` replaces old `xmin` values with a special `FrozenTransactionId` token that is considered visible to all transactions. Tune `vacuum_freeze_min_age` and `vacuum_freeze_table_age` to control when freezing happens.

Monitoring: `SELECT max_age FROM pg_database` or `SELECT datfrozenxid FROM pg_database` — alert when `age(datfrozenxid) > 1_500_000_000`.

## InnoDB MVCC vs Postgres MVCC

| Dimension | Postgres | InnoDB |
|---|---|---|
| Old row version storage | In-place in heap page (after the live tuple) | Undo log (separate tablespace) |
| Dead tuple cleanup | VACUUM background process | InnoDB purge thread (automatic) |
| Long transaction cost | Bloats heap, delays VACUUM horizon | Grows undo log segment |
| XID wraparound risk | Yes (requires VACUUM FREEZE) | No (InnoDB uses a 48-bit SCN, not 32-bit XID) |
| Visibility overhead | Per-row visibility check on every scan | Same (undo chain traversal) |

## Debugging MVCC

Failures here manifest as table bloat, stalled VACUUM, and XID wraparound risk.

| Symptom | Likely cause | Fix |
|---|---|---|
| Table scan slow despite indexes and low live row count | Dead tuple bloat; autovacuum lagging behind writes | Run `VACUUM ANALYZE`; tune `autovacuum_vacuum_scale_factor = 0.01` on the table |
| `dead_pct > 20%` on a hot table | Autovacuum throttled; `autovacuum_vacuum_cost_delay` too high | Reduce `autovacuum_vacuum_cost_delay`; increase `autovacuum_vacuum_cost_limit` |
| Long-running transaction blocking VACUUM | Old transaction holding the XID horizon; dead tuples remain potentially visible | Identify and terminate with `SELECT pg_terminate_backend(pid)`; set `idle_in_transaction_session_timeout` |
| PostgreSQL warns about XID wraparound approaching | Table never frozen; `age(datfrozenxid)` > 1.5 billion | Run `VACUUM FREEZE` during maintenance; tune `vacuum_freeze_max_age` |
| Non-repeatable read in a READ COMMITTED transaction | Statement-level snapshot allows seeing concurrent commits between queries | Upgrade to REPEATABLE READ if consistent view is required for the transaction |
| `VACUUM FULL` causes application downtime | Exclusive table lock held for duration of table rewrite | Use `pg_repack` extension for online space reclamation |
| InnoDB undo log growing unbounded | Long-running transaction keeping a read view open | Kill the transaction; monitor `information_schema.INNODB_TRX` for long-runners |
| Write skew anomaly despite REPEATABLE READ | Snapshot isolation does not prevent write skew (two transactions reading and updating different but logically related rows) | Upgrade to SERIALIZABLE isolation in Postgres (SSI) |

### Diagnose each

```bash
# Find tables with high dead tuple ratio
psql -c "SELECT relname, n_live_tup, n_dead_tup,
  round(n_dead_tup::numeric / nullif(n_live_tup, 0) * 100, 1) AS dead_pct,
  last_autovacuum FROM pg_stat_all_tables
  WHERE schemaname = 'public' ORDER BY n_dead_tup DESC LIMIT 10;"

# Check XID age for wraparound risk
psql -c "SELECT datname, age(datfrozenxid) AS xid_age FROM pg_database ORDER BY xid_age DESC;"

# Find long-running transactions blocking VACUUM
psql -c "SELECT pid, now() - query_start AS duration, state, query
  FROM pg_stat_activity WHERE state != 'idle' ORDER BY duration DESC LIMIT 10;"
```

## Checkpoint

You're ready for the next module when you can, without looking anything up:

1. Explain the MVCC core promise and describe how `xmin`/`xmax` on a PostgreSQL heap tuple implement it.
2. Walk through what happens at the row storage level when you run `UPDATE accounts SET balance = 200 WHERE id = 1` in Postgres.
3. Distinguish Read Committed from Repeatable Read in Postgres in terms of when the transaction snapshot is taken.
4. Explain write skew, give a concrete example, and state which isolation level in Postgres prevents it and how (SSI mechanism).
5. Explain what a dead tuple is, why autovacuum might fail to remove it, and which metric you check to detect bloat.
6. Describe XID wraparound: the 2-billion limit, what goes wrong without `VACUUM FREEZE`, and how to monitor proximity to the limit.
7. Compare Postgres MVCC (heap-based old versions) with InnoDB MVCC (undo log) in terms of where old row versions live and how they are cleaned up.
8. State what `VACUUM` does vs `VACUUM FULL` and name the production-safe alternative to `VACUUM FULL` for online space reclamation.

➡ Next: Module 6 — Buffer Pool Management: LRU, Dirty Pages, and PostgreSQL Tuning
