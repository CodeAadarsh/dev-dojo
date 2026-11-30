# Solution — Qdrant Snapshot Restore

## Complete Walkthrough

```bash
NS="dojo-qdrant-restore"

# Step 1 — Trigger snapshot creation
kubectl -n "$NS" exec qdrant-0 -- \
  curl -s -X POST http://localhost:6333/collections/source/snapshots
# Returns: {"result":{"name":"source-<timestamp>-<uuid>.snapshot","creation_time":"...","size":...},"status":"ok",...}

# Step 2 — Find the filename
SNAPSHOT=$(kubectl -n "$NS" exec qdrant-0 -- \
  ls /qdrant/snapshots/source/ 2>/dev/null | head -1)
echo "Snapshot: $SNAPSHOT"

# Step 3 — Restore into 'restored' collection
kubectl -n "$NS" exec qdrant-0 -- \
  curl -s -X POST \
  "http://localhost:6333/collections/restored/snapshots/upload?priority=snapshot" \
  -H "Content-Type: multipart/form-data" \
  -F "snapshot=@/qdrant/snapshots/source/${SNAPSHOT}"
# Returns: {"result":true,"status":"ok",...}

# Step 4 — Verify
kubectl -n "$NS" exec qdrant-0 -- \
  curl -s -X POST http://localhost:6333/collections/restored/points/count \
  -H "Content-Type: application/json" \
  -d '{"exact": true}'
# Returns: {"result":{"count":500},...}
```

## How Snapshot Restore Works

1. `POST /collections/{name}/snapshots` triggers Qdrant to serialise the HNSW graph, all vectors, and all payload data into a tar.gz archive and write it to `SNAPSHOTS_PATH/{name}/`.

2. The `upload?priority=snapshot` endpoint accepts a multipart form upload. Qdrant decompresses the archive and reconstructs the collection from the serialised data. The collection name in the restored instance is specified in the URL (`/collections/restored/`), not taken from the archive.

3. `priority=snapshot` means the restored collection configuration (dimension, distance metric, HNSW parameters) is taken from the snapshot rather than from an explicit creation call. Without this flag you would need to create the collection first with matching config.

## Production Backup Pattern

```bash
# CronJob approach
kubectl -n "$NS" exec qdrant-0 -- \
  curl -s -X POST http://localhost:6333/collections/source/snapshots

SNAP=$(kubectl -n "$NS" exec qdrant-0 -- ls /qdrant/snapshots/source/ | tail -1)

# Copy snapshot out of pod to local or S3
kubectl -n "$NS" cp qdrant-0:/qdrant/snapshots/source/$SNAP /tmp/$SNAP
# Then: aws s3 cp /tmp/$SNAP s3://my-bucket/qdrant-backups/
```
