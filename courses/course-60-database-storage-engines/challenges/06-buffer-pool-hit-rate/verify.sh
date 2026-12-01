#!/usr/bin/env bash
set -uo pipefail
fail() { echo "FAIL: $1" >&2; exit 1; }

NAMESPACE="dojo-buffer-pool"

kubectl get namespace "$NAMESPACE" > /dev/null 2>&1 || fail "Namespace $NAMESPACE not found — run setup.sh first"
kubectl get deploy postgres-buf -n "$NAMESPACE" > /dev/null 2>&1 || fail "Deployment postgres-buf not found — run setup.sh first"

# Run a warm-up read workload to populate the buffer pool
kubectl exec -n "$NAMESPACE" deploy/postgres-buf -- \
  psql -U postgres -d bufdb -c \
  "SELECT count(*) FROM readings WHERE sensor_id BETWEEN 1 AND 500;" > /dev/null 2>&1 || true

# Reset stats to get a clean measurement
kubectl exec -n "$NAMESPACE" deploy/postgres-buf -- \
  psql -U postgres -d bufdb -c "SELECT pg_stat_reset();" > /dev/null 2>&1 || true

# Run the target workload
kubectl exec -n "$NAMESPACE" deploy/postgres-buf -- \
  psql -U postgres -d bufdb -c \
  "SELECT count(*) FROM readings WHERE sensor_id BETWEEN 1 AND 500;" > /dev/null 2>&1 || true

# Check hit rate
HIT_PCT=$(kubectl exec -n "$NAMESPACE" deploy/postgres-buf -- \
  psql -U postgres -d bufdb -t -A -c \
  "SELECT round(blks_hit::numeric / nullif(blks_hit + blks_read, 0) * 100, 2) FROM pg_stat_database WHERE datname='bufdb';" \
  2>/dev/null | tr -d '[:space:]')

[ -n "$HIT_PCT" ] || fail "Could not query hit rate — is the pod running?"

# Compare as integers (multiply by 100 to handle decimals)
HIT_INT=$(printf '%s' "$HIT_PCT" | awk '{printf "%d", $1 * 100}')
[ "$HIT_INT" -ge 9900 ] || fail "Buffer hit rate=$HIT_PCT% is below 99% — increase shared_buffers in the ConfigMap and restart the deployment"

# Check shared_buffers was actually increased
SB=$(kubectl exec -n "$NAMESPACE" deploy/postgres-buf -- \
  psql -U postgres -d bufdb -t -A -c "SHOW shared_buffers;" 2>/dev/null | tr -d '[:space:]')

[ "$SB" != "16MB" ] || fail "shared_buffers is still 16MB — edit the ConfigMap and restart the deployment"

echo 'KUBE{buffer_pool_hit_rate_above_ninety_nine}'
