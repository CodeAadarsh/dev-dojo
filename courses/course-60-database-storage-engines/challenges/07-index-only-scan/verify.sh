#!/usr/bin/env bash
set -uo pipefail
fail() { echo "FAIL: $1" >&2; exit 1; }

NAMESPACE="dojo-index-scan"

kubectl get namespace "$NAMESPACE" > /dev/null 2>&1 || fail "Namespace $NAMESPACE not found — run setup.sh first"
kubectl get deploy postgres-idx -n "$NAMESPACE" > /dev/null 2>&1 || fail "Deployment postgres-idx not found — run setup.sh first"

# Check covering index exists
IDX_EXISTS=$(kubectl exec -n "$NAMESPACE" deploy/postgres-idx -- \
  psql -U postgres -d idxdb -t -A -c \
  "SELECT count(*) FROM pg_indexes WHERE tablename='events' AND indexname='idx_events_covering';" \
  2>/dev/null | tr -d '[:space:]')

[ "$IDX_EXISTS" = "1" ] || fail "Index idx_events_covering not found — create it with: CREATE INDEX idx_events_covering ON events(occurred_at, user_id, event_type);"

# Run VACUUM silently to ensure visibility map is set
kubectl exec -n "$NAMESPACE" deploy/postgres-idx -- \
  psql -U postgres -d idxdb -c "VACUUM ANALYZE events;" > /dev/null 2>&1 || true

# Check EXPLAIN uses Index Only Scan
EXPLAIN_OUT=$(kubectl exec -n "$NAMESPACE" deploy/postgres-idx -- \
  psql -U postgres -d idxdb -t -A -c \
  "EXPLAIN SELECT user_id, event_type, occurred_at FROM events WHERE occurred_at BETWEEN '2024-01-01' AND '2024-01-31';" \
  2>/dev/null)

printf '%s\n' "$EXPLAIN_OUT" | grep -qi 'Index Only Scan' || \
  fail "Query plan does not show 'Index Only Scan' — ensure idx_events_covering includes all 3 columns (occurred_at, user_id, event_type) and VACUUM ANALYZE has been run"

echo 'KUBE{index_only_scan_no_heap_fetch}'
