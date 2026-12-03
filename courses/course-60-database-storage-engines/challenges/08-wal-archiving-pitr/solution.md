PITR step-by-step:

1. Get the target time: `cat ~/.kube-dojo-work/database-storage-engines/08-wal-archiving-pitr/target_time.txt`

2. Create recovery.signal (triggers Postgres to enter recovery mode on startup):
   ```bash
   kubectl exec -n dojo-pitr deploy/postgres-pitr -- \
     touch /var/lib/postgresql/data/pgdata/recovery.signal
   ```

3. Set recovery parameters via `ALTER SYSTEM` (writes to `$PGDATA/postgresql.auto.conf`, always read alongside the ConfigMap-mounted config_file — appending to `$PGDATA/postgresql.conf` is ignored here):
   ```bash
   TARGET_TIME=$(cat ~/.kube-dojo-work/database-storage-engines/08-wal-archiving-pitr/target_time.txt)
   kubectl exec -n dojo-pitr deploy/postgres-pitr -- \
     psql -U postgres -d pitrdb -c "
       ALTER SYSTEM SET recovery_target_time = '${TARGET_TIME}';
       ALTER SYSTEM SET recovery_target_action = 'promote';
       ALTER SYSTEM SET restore_command = 'cp /var/lib/postgresql/wal-archive/%f %p';
     "
   ```

4. Restart: `kubectl rollout restart deployment/postgres-pitr -n dojo-pitr`

5. After restart, Postgres replays WAL up to the target time and promotes (becomes writable). The 100 `before-pitr` rows exist; the 50 `after-pitr` rows do not.
