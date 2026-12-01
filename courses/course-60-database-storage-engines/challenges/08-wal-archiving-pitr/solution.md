PITR step-by-step:

1. Get the target time: `cat ~/.kube-dojo-work/database-storage-engines/08-wal-archiving-pitr/target_time.txt`

2. Create recovery.signal (triggers Postgres to enter recovery mode on startup):
   ```bash
   kubectl exec -n dojo-pitr deploy/postgres-pitr -- \
     touch /var/lib/postgresql/data/pgdata/recovery.signal
   ```

3. Append recovery config to postgresql.conf:
   ```bash
   kubectl exec -n dojo-pitr deploy/postgres-pitr -- sh -c "
     echo \"recovery_target_time = '2024-XX-XX XX:XX:XX'\" >> /var/lib/postgresql/data/pgdata/postgresql.conf
     echo \"recovery_target_action = 'promote'\" >> /var/lib/postgresql/data/pgdata/postgresql.conf
     echo \"restore_command = 'cp /var/lib/postgresql/wal-archive/%f %p'\" >> /var/lib/postgresql/data/pgdata/postgresql.conf
   "
   ```

4. Restart: `kubectl rollout restart deployment/postgres-pitr -n dojo-pitr`

5. After restart, Postgres replays WAL up to the target time and promotes (becomes writable). The 100 `before-pitr` rows exist; the 50 `after-pitr` rows do not.
