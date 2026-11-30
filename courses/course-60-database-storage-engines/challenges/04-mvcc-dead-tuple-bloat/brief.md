# Challenge 04 — MVCC Dead Tuple Bloat

## Background

PostgreSQL's MVCC model never updates rows in place — every UPDATE creates a new row version and marks the old one as "dead" (deleted). These dead tuples accumulate on disk until VACUUM cleans them up. Without regular VACUUM, a table that is updated frequently can have far more dead tuples than live ones, wasting disk space and slowing down sequential scans.

## Setup

Run `setup.sh` to deploy a PostgreSQL instance with a pre-bloated table:
- Table `counters` has 1,000 rows.
- Each row has been updated ~500 times (500,000 total UPDATE operations).
- Autovacuum is disabled for the table, so dead tuples accumulate.

## Your Task

1. First, observe the dead tuple count:
   ```bash
   kubectl exec -n dojo-mvcc-vacuum deploy/postgres-mvcc -- \
     psql -U postgres -d mvccdb -t -c \
     "SELECT n_live_tup, n_dead_tup FROM pg_stat_all_tables WHERE relname='counters';"
   ```

2. Run VACUUM ANALYZE on the table:
   ```bash
   kubectl exec -n dojo-mvcc-vacuum deploy/postgres-mvcc -- \
     psql -U postgres -d mvccdb -c "VACUUM ANALYZE counters;"
   ```

3. Verify that `n_dead_tup` is now 0:
   ```bash
   kubectl exec -n dojo-mvcc-vacuum deploy/postgres-mvcc -- \
     psql -U postgres -d mvccdb -t -c \
     "SELECT n_dead_tup FROM pg_stat_all_tables WHERE relname='counters';"
   ```

4. Run `verify.sh` to confirm the cleanup and collect the flag.

## Key Concepts

- `n_dead_tup` in `pg_stat_all_tables` counts dead tuples not yet reclaimed by VACUUM.
- VACUUM marks dead tuple space as free — it does NOT shrink the file. Use VACUUM FULL for that (but it locks the table).
- `VACUUM ANALYZE` also updates planner statistics, which is best practice.

## Verification

```bash
bash setup.sh
kubectl wait --for=condition=Ready pod -l app=postgres-mvcc -n dojo-mvcc-vacuum --timeout=120s
# ... run VACUUM ANALYZE ...
bash verify.sh
```
