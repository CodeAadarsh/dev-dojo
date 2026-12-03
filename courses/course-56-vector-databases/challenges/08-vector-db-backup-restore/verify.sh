#!/usr/bin/env bash
set -uo pipefail

FLAG='KUBE{qdrant_snapshot_restore_complete}'

NS="dojo-qdrant-restore"

fail() { echo "FAIL: $1" >&2; exit 1; }

kubectl get ns "$NS" >/dev/null 2>&1 || fail "namespace '$NS' missing — run setup.sh first"

kubectl -n "$NS" get pod qdrant-0 >/dev/null 2>&1 || \
  fail "pod qdrant-0 not found — run setup.sh first"

READY=$(kubectl -n "$NS" get pod qdrant-0 \
  -o jsonpath='{.status.conditions[?(@.type=="Ready")].status}')
[ "$READY" = "True" ] || fail "pod qdrant-0 is not Ready"

# Check source collection still exists (sanity)
SOURCE_OK=$(kubectl -n "$NS" exec qdrant-0 -- \
  curl -sf http://localhost:6333/collections/source 2>/dev/null | grep -c '"status":"green"' || echo "0")
[ "$SOURCE_OK" -gt 0 ] || fail "source collection not found or not green — run setup.sh first"

# Check restored collection exists
RESTORED_OK=$(kubectl -n "$NS" exec qdrant-0 -- \
  curl -sf http://localhost:6333/collections/restored 2>/dev/null | grep -c '"status"' || echo "0")
[ "$RESTORED_OK" -gt 0 ] || \
  fail "'restored' collection not found — upload the snapshot first: curl -X POST 'http://localhost:6333/collections/restored/snapshots/upload?priority=snapshot' -F 'snapshot=@/qdrant/snapshots/source/<filename>'"

# Get vector count from restored collection
COUNT_JSON=$(kubectl -n "$NS" exec qdrant-0 -- \
  curl -sf -X POST http://localhost:6333/collections/restored/points/count \
  -H "Content-Type: application/json" \
  -d '{"exact": true}' 2>/dev/null)

[ -n "$COUNT_JSON" ] || fail "failed to get point count from 'restored' collection"

COUNT=$(echo "$COUNT_JSON" | grep -Eo '"count":[0-9]+' | cut -d: -f2 | head -1 || echo "0")

[ -n "$COUNT" ] && [ "$COUNT" -eq 500 ] 2>/dev/null || \
  fail "'restored' collection has $COUNT vectors; expected exactly 500 — restore from the source snapshot"

echo "source collection    : exists, green"
echo "restored collection  : exists"
echo "vector count         : $COUNT (expected 500)"
echo ""
echo "Snapshot restore verified."
echo "Submit this flag in the platform:"
echo ""
echo "    $FLAG"
