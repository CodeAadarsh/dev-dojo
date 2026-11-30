# Challenge 03 — WAL Crash Recovery

## Background

PostgreSQL's Write-Ahead Log ensures that committed transactions survive crashes. When a pod is forcibly killed (SIGKILL, OOM), PostgreSQL restarts and replays WAL from the last checkpoint, recovering all committed data. Uncommitted transactions are silently discarded — Postgres MVCC leaves no trace of them.

## Setup

Run `setup.sh` to deploy a PostgreSQL instance with a pre-loaded scenario:

1. A table `events` is created with 100 rows pre-inserted (all committed).
2. A second batch of 50 rows is inserted in a transaction that is left **uncommitted** at crash time.
3. The pod is then deleted (simulating a crash).
4. A new pod starts from the same PVC — WAL replay happens automatically on startup.

After the pod restarts and becomes ready, the database should have exactly the rows from committed transactions.

## Your Task

1. Run `setup.sh` — this takes ~90 seconds (pod restart cycle).
2. Wait for the new pod to become Ready.
3. Query the row count:
   ```bash
   kubectl exec -n dojo-wal-recovery deploy/postgres-wal -- \
     psql -U postgres -d recoverydb -t -c "SELECT COUNT(*) FROM events;"
   ```
4. Write your finding to `~/.kube-dojo-work/database-storage-engines/03-wal-crash-recovery/answers.txt`:
   ```
   recovered_row_count=N
   ```
5. Run `verify.sh`.

## What to Expect

After WAL replay, only committed rows should be present. The 50-row uncommitted transaction is rolled back automatically. Think: how many total rows are committed?

## Verification

```bash
bash setup.sh
kubectl wait --for=condition=Ready pod -l app=postgres-wal -n dojo-wal-recovery --timeout=120s
kubectl exec -n dojo-wal-recovery deploy/postgres-wal -- \
  psql -U postgres -d recoverydb -t -c "SELECT COUNT(*) FROM events;"
bash verify.sh
```
