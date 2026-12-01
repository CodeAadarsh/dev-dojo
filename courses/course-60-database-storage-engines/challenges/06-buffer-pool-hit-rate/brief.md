# Challenge 06 — Buffer Pool Hit Rate

## Background

PostgreSQL's `shared_buffers` is the in-memory buffer pool where hot data pages live. If `shared_buffers` is too small relative to your working set, the database continuously evicts pages and re-reads them from disk — measurable as a low buffer hit rate in `pg_stat_database`.

A healthy OLTP system should have a buffer hit rate > 99%.

## Setup

Run `setup.sh` to deploy a PostgreSQL instance with a deliberately undersized `shared_buffers` and a table of 100,000 rows.

## Your Task

1. Observe the low hit rate under a read workload:
   ```bash
   kubectl exec -n dojo-buffer-pool deploy/postgres-buf -- \
     psql -U postgres -d bufdb -t -c \
     "SELECT round(blks_hit::numeric / nullif(blks_hit + blks_read, 0) * 100, 2) AS hit_pct
      FROM pg_stat_database WHERE datname='bufdb';"
   ```

2. The PostgreSQL config is in a ConfigMap. Update it to increase `shared_buffers`:
   ```bash
   kubectl edit configmap postgres-buf-config -n dojo-buffer-pool
   # Change shared_buffers from 16MB to 128MB
   # Change effective_cache_size from 32MB to 256MB
   ```

3. Restart the deployment to apply the config:
   ```bash
   kubectl rollout restart deployment/postgres-buf -n dojo-buffer-pool
   kubectl wait --for=condition=Ready pod -l app=postgres-buf -n dojo-buffer-pool --timeout=60s
   ```

4. Run the read workload to warm the buffer pool:
   ```bash
   kubectl exec -n dojo-buffer-pool deploy/postgres-buf -- \
     psql -U postgres -d bufdb -c \
     "SELECT count(*) FROM generate_series(1,500) AS g JOIN readings ON readings.sensor_id = g;"
   ```

5. Run `verify.sh` — it checks that `buffers_clean` from `pg_stat_bgwriter` is low relative to total buffer accesses (indicating the bgwriter is not under pressure) and that the hit rate is > 99%.

## Verification

```bash
bash setup.sh
kubectl wait --for=condition=Ready pod -l app=postgres-buf -n dojo-buffer-pool --timeout=90s
# ... tune shared_buffers and restart ...
bash verify.sh
```
