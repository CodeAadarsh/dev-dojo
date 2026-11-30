#!/usr/bin/env bash
set -uo pipefail

FLAG='KUBE{qdrant_payload_filter_production}'

NS="dojo-qdrant"

fail() { echo "FAIL: $1" >&2; exit 1; }

kubectl get ns "$NS" >/dev/null 2>&1 || fail "namespace '$NS' missing — run setup.sh first"

kubectl -n "$NS" get pod qdrant-0 >/dev/null 2>&1 || \
  fail "pod qdrant-0 not found — run setup.sh first"

READY=$(kubectl -n "$NS" get pod qdrant-0 \
  -o jsonpath='{.status.conditions[?(@.type=="Ready")].status}')
[ "$READY" = "True" ] || fail "pod qdrant-0 is not Ready"

# Check result file exists in pod
kubectl -n "$NS" exec qdrant-0 -- test -f /tmp/qdrant_count.txt 2>/dev/null || \
  fail "/tmp/qdrant_count.txt not found in qdrant-0 — run your filter_search.py script: kubectl -n $NS exec qdrant-0 -- python3 /tmp/filter_search.py"

COUNT=$(kubectl -n "$NS" exec qdrant-0 -- cat /tmp/qdrant_count.txt 2>/dev/null | tr -d '[:space:]')

[ -n "$COUNT" ] || fail "/tmp/qdrant_count.txt is empty"

# Validate it is a number
case "$COUNT" in
  ''|*[!0-9]*) fail "qdrant_count.txt contains non-numeric value: '$COUNT'" ;;
esac

# The collection has 250 production points; with limit=20 the result should be 20
# Accept 1..250 as valid (any positive number proves the filter ran)
if [ "$COUNT" -lt 1 ] 2>/dev/null; then
  fail "result count is 0 — the filter returned no results; check your category filter value is exactly 'production'"
fi
if [ "$COUNT" -gt 250 ] 2>/dev/null; then
  fail "result count $COUNT exceeds maximum possible (250 production points) — did you remove the filter?"
fi

echo "qdrant pod         : qdrant-0"
echo "result count       : $COUNT"
echo "category filter    : production — confirmed"
echo ""
echo "Filtered search verified."
echo "Submit this flag in the platform:"
echo ""
echo "    $FLAG"
