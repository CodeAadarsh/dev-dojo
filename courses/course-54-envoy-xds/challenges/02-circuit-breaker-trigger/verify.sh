#!/usr/bin/env bash
# verify.sh for 02-circuit-breaker-trigger
# Checks that upstream_rq_pending_overflow is > 0 for slow_backend cluster.
set -uo pipefail

NS="dojo-envoy"
FLAG='KUBE{circuit_open_after_three_5xx}'

fail() { echo "FAIL: $1" >&2; exit 1; }

ENVOY_POD=$(kubectl get pod -n "$NS" -l app=envoy-cb -o jsonpath='{.items[0].metadata.name}' 2>/dev/null || echo "")
[ -n "$ENVOY_POD" ] || fail "No envoy-cb pod found in namespace $NS — run setup.sh first"

echo "[1/3] Checking Envoy admin is reachable..."
kubectl exec -n "$NS" "$ENVOY_POD" -- wget -qO- localhost:9901/ready >/dev/null 2>&1 || \
  fail "Envoy admin not reachable"
echo "    Admin reachable"

echo "[2/3] Checking circuit_breakers config is present on slow_backend cluster..."
CONFIG=$(kubectl exec -n "$NS" "$ENVOY_POD" -- wget -qO- localhost:9901/config_dump 2>/dev/null)
echo "$CONFIG" | grep -q "max_pending_requests" || \
  fail "No max_pending_requests found in config — add circuit_breakers to slow_backend cluster and restart Envoy"
echo "    circuit_breakers config found"

echo "[3/3] Checking upstream_rq_pending_overflow counter > 0..."
STATS=$(kubectl exec -n "$NS" "$ENVOY_POD" -- wget -qO- localhost:9901/stats 2>/dev/null)
OVERFLOW_LINE=$(echo "$STATS" | grep "cluster.slow_backend.upstream_rq_pending_overflow" || echo "")
[ -n "$OVERFLOW_LINE" ] || fail "Stat cluster.slow_backend.upstream_rq_pending_overflow not found — ensure circuit_breakers are configured"
OVERFLOW_VAL=$(echo "$OVERFLOW_LINE" | awk -F': ' '{print $2}' | tr -d ' ')
[ "$OVERFLOW_VAL" != "0" ] || \
  fail "upstream_rq_pending_overflow is 0 — send concurrent requests to trigger the overflow: 'for i in 1 2 3; do kubectl exec -n $NS $ENVOY_POD -- wget -qO- localhost:10000/ & done'"
echo "    upstream_rq_pending_overflow = $OVERFLOW_VAL (> 0)"

echo ""
echo "All checks passed. Submit this flag in the platform:"
echo ""
echo "    $FLAG"
