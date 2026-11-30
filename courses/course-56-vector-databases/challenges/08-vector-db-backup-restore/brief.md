# Challenge 8 — Qdrant Snapshot Restore

## Situation

Qdrant is running in the `dojo-qdrant-restore` namespace with a collection `source` containing 500 vectors. Your task: take a snapshot of the `source` collection and restore it into a new collection called `restored`. After restore, `restored` must contain exactly 500 vectors.

This simulates a production disaster recovery procedure: an operator takes a snapshot, copies it to a safe location, then restores it to a new namespace (or cluster) to verify recoverability.

## Setup

```bash
bash challenges/08-vector-db-backup-restore/setup.sh
```

## Task

Inside the `qdrant-0` pod (which runs both Qdrant and has access to the filesystem):

### Step 1 — Create a snapshot

```bash
kubectl -n dojo-qdrant-restore exec qdrant-0 -- \
  curl -s -X POST http://localhost:6333/collections/source/snapshots
```

This returns JSON with the snapshot filename. Note it.

### Step 2 — List snapshots

```bash
kubectl -n dojo-qdrant-restore exec qdrant-0 -- \
  curl -s http://localhost:6333/collections/source/snapshots
```

### Step 3 — Restore into 'restored'

The snapshot file is on the pod filesystem at `/qdrant/snapshots/source/<filename>`. Use the upload endpoint:

```bash
kubectl -n dojo-qdrant-restore exec qdrant-0 -- \
  curl -s -X POST \
  "http://localhost:6333/collections/restored/snapshots/upload?priority=snapshot" \
  -H "Content-Type: multipart/form-data" \
  -F "snapshot=@/qdrant/snapshots/source/<filename>"
```

### Step 4 — Verify the count

```bash
kubectl -n dojo-qdrant-restore exec qdrant-0 -- \
  curl -s -X POST http://localhost:6333/collections/restored/points/count \
  -H "Content-Type: application/json" \
  -d '{"exact": true}'
```

Expected: `{"result":{"count":500},...}`

## Verification

```bash
bash challenges/08-vector-db-backup-restore/verify.sh
```

The verifier checks the count of the `restored` collection via `kubectl exec curl`.
