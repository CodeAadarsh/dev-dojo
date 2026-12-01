#!/usr/bin/env bash
# verify.sh for 06-outlier-detection-ejection
# Checks that outlier_detection.ejections_active > 0 for mixed_backends cluster.
set -uo pipefail

NS="dojo-envoy"
FLAG='KUBE{outlier_ejection_active_nonzero}'

fail() { echo "FAIL: $1" >&2; exit 1; }

ENVOY_POD=$(kubectl get pod -n "$NS" -l app=envoy-od -o jsonpath='{.items[0].metadata.name}' 2>/dev/null || echo "")
[ -n "$ENVOY_POD" ] || fail "No envoy-od pod found in namespace $NS — run setup.sh first"

echo "[1/3] Checking Envoy admin is reachable..."
kubectl exec -n "$NS" "$ENVOY_POD" -- wget -qO- localhost:9901/ready >/dev/null 2>&1 || \
  fail "Envoy admin not reachable"
echo "    Admin reachable"

echo "[2/3] Checking outlier_detection config is present..."
CONFIG=$(kubectl exec -n "$NS" "$ENVOY_POD" -- wget -qO- localhost:9901/config_dump 2>/dev/null)
echo "$CONFIG" | grep -q "consecutive_5xx" || \
  fail "outlier_detection with consecutive_5xx not found — add it to mixed_backends cluster and restart Envoy"
echo "    outlier_detection config found"

echo "[3/3] Checking ejections_active > 0 (may send trigger requests if zero)..."
# Try up to 3 times: send 10 requests then check
for attempt in 1 2 3; do
  STATS=$(kubectl exec -n "$NS" "$ENVOY_POD" -- wget -qO- localhost:9901/stats 2>/dev/null)
  EJECTIONS=$(echo "$STATS" | grep "cluster.mixed_backends.outlier_detection.ejections_active" | awk -F': ' '{print $2}' | tr -d ' ' || echo "0")
  if [ "${EJECTIONS:-0}" != "0" ] && [ "${EJECTIONS:-0}" != "" ]; then
    echo "    ejections_active = $EJECTIONS (> 0)"
    break
  fi
  echo "    Attempt $attempt: ejections_active=${EJECTIONS:-0} — sending 6 requests to trigger..."
  for i in $(seq 1 6); do
    kubectl exec -n "$NS" "$ENVOY_POD" -- wget -qO- localhost:10000/ >/dev/null 2>&1 || true
  done
  sleep 2
done

STATS=$(kubectl exec -n "$NS" "$ENVOY_POD" -- wget -qO- localhost:9901/stats 2>/dev/null)
EJECTIONS=$(echo "$STATS" | grep "cluster.mixed_backends.outlier_detection.ejections_active" | awk -F': ' '{print $2}' | tr -d ' ' || echo "0")
[ "${EJECTIONS:-0}" != "0" ] && [ "${EJECTIONS:-0}" != "" ] || \
  fail "ejections_active is still 0 — ensure consecutive_5xx: 3 is configured and that bad-backend is returning 500s"
echo "    ejections_active = $EJECTIONS (> 0)"

echo ""
echo "All checks passed. Submit this flag in the platform:"
echo ""
echo "    $FLAG"
