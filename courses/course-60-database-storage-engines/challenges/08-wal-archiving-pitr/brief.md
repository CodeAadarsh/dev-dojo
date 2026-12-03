# Challenge 08 — WAL Archiving & Point-In-Time Recovery

## Background

WAL archiving allows you to recover a PostgreSQL database to any point in time, not just the last checkpoint. This is the foundation of disaster recovery in production: take a base backup, archive WAL continuously, and you can restore to any second in between.

PITR process:
1. Restore a base backup (the starting point).
2. Configure `recovery_target_time` in `recovery.conf` (or `postgresql.conf` in PG12+).
3. Start PostgreSQL — it replays WAL up to the target timestamp and stops.
4. `SELECT pg_wal_replay_pause();` or promote to make the database writable.

## Setup

Run `setup.sh` to deploy a PostgreSQL instance with:
- WAL archiving enabled to `/var/lib/postgresql/wal-archive/` inside the pod.
- A sequence of inserts at different timestamps, separated by `pg_switch_wal()` to force WAL segment archiving.
- A checkpoint recorded at a known time (`T1`).
- After `T1`: 100 rows inserted with label `before-pitr`.
- At `T2` (after the 100 rows): a marker file is written.
- After `T2`: 50 more rows with label `after-pitr` are inserted.

Your goal is to restore to time `T2` so that only the 100 `before-pitr` rows exist.

## Your Task

1. Run `setup.sh` and note the **target_time** printed at the end.

2. Create `recovery.signal` in PGDATA (presence of this file tells PostgreSQL to enter recovery mode on the next start):
   ```bash
   kubectl exec -n dojo-pitr deploy/postgres-pitr -- \
     touch /var/lib/postgresql/data/pgdata/recovery.signal
   ```

3. Set recovery parameters via `ALTER SYSTEM` and restart. `ALTER SYSTEM` writes to `$PGDATA/postgresql.auto.conf`, which PostgreSQL always reads alongside the custom `config_file` — appending to `$PGDATA/postgresql.conf` will not work because this deployment starts with `-c config_file=/etc/postgresql/postgresql.conf` (ConfigMap-mounted):
   ```bash
   TARGET_TIME=$(cat ~/.kube-dojo-work/database-storage-engines/08-wal-archiving-pitr/target_time.txt)
   kubectl exec -n dojo-pitr deploy/postgres-pitr -- \
     psql -U postgres -d pitrdb -c "
       ALTER SYSTEM SET recovery_target_time = '${TARGET_TIME}';
       ALTER SYSTEM SET recovery_target_action = 'promote';
       ALTER SYSTEM SET restore_command = 'cp /var/lib/postgresql/wal-archive/%f %p';
     "
   kubectl rollout restart deployment/postgres-pitr -n dojo-pitr
   kubectl wait --for=condition=Ready pod -l app=postgres-pitr -n dojo-pitr --timeout=120s
   ```

4. Query the row count after recovery:
   ```bash
   kubectl exec -n dojo-pitr deploy/postgres-pitr -- \
     psql -U postgres -d pitrdb -t -c "SELECT COUNT(*) FROM milestones;"
   ```

5. Run `verify.sh` — it checks that exactly 100 rows with label `before-pitr` are present.

## Verification

```bash
bash setup.sh
# ... touch recovery.signal, ALTER SYSTEM SET recovery params, restart ...
bash verify.sh
```
