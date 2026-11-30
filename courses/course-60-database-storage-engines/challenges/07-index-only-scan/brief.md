# Challenge 07 — Index-Only Scan

## Background

A **covering index** includes all columns required by a query. When the query planner detects that all needed columns are in the index, it performs an **IndexOnlyScan** — it never touches the heap (the actual table data). This eliminates the double-lookup cost and can make a query 10–100× faster on large tables.

In PostgreSQL, an IndexOnlyScan still consults the **visibility map** to verify tuples are visible (VACUUM updates the visibility map). Without a recent VACUUM, Postgres falls back to heap fetches even with a covering index.

## Setup

Run `setup.sh` to deploy a PostgreSQL instance with a table and a partial index that does NOT cover the query. The query is:

```sql
SELECT user_id, event_type, occurred_at
FROM events
WHERE occurred_at BETWEEN '2024-01-01' AND '2024-01-31';
```

The current index only covers `occurred_at`. It forces an **IndexScan** (not IndexOnlyScan) because `user_id` and `event_type` are not in the index.

## Your Task

1. Verify the current plan uses IndexScan (not IndexOnlyScan):
   ```bash
   kubectl exec -n dojo-index-scan deploy/postgres-idx -- \
     psql -U postgres -d idxdb -c \
     "EXPLAIN SELECT user_id, event_type, occurred_at FROM events
      WHERE occurred_at BETWEEN '2024-01-01' AND '2024-01-31';"
   ```

2. Create a covering index that includes all three columns:
   ```sql
   CREATE INDEX idx_events_covering ON events(occurred_at, user_id, event_type);
   ```

3. Run VACUUM to update the visibility map (required for IndexOnlyScan):
   ```bash
   kubectl exec -n dojo-index-scan deploy/postgres-idx -- \
     psql -U postgres -d idxdb -c "VACUUM ANALYZE events;"
   ```

4. Verify the plan now shows `Index Only Scan`:
   ```bash
   kubectl exec -n dojo-index-scan deploy/postgres-idx -- \
     psql -U postgres -d idxdb -c \
     "EXPLAIN SELECT user_id, event_type, occurred_at FROM events
      WHERE occurred_at BETWEEN '2024-01-01' AND '2024-01-31';"
   ```

5. Run `verify.sh`.

## Verification

```bash
bash setup.sh
kubectl wait --for=condition=Ready pod -l app=postgres-idx -n dojo-index-scan --timeout=90s
# ... create covering index and VACUUM ...
bash verify.sh
```
