#!/usr/bin/env bash
# verify.sh for 05-wasm-filter-deploy
# Checks that the WASM filter is loaded and logs request path (checks envoy logs for [dojo-wasm]).
set -uo pipefail

NS="dojo-envoy"
FLAG='KUBE{wasm_filter_path_logger_deployed}'

fail() { echo "FAIL: $1" >&2; exit 1; }

ENVOY_POD=$(kubectl get pod -n "$NS" -l app=envoy-wasm -o jsonpath='{.items[0].metadata.name}' 2>/dev/null || echo "")
[ -n "$ENVOY_POD" ] || fail "No envoy-wasm pod found in namespace $NS — run setup.sh first"

echo "[1/4] Checking Envoy admin is reachable..."
kubectl exec -n "$NS" "$ENVOY_POD" -- wget -qO- localhost:9901/ready >/dev/null 2>&1 || \
  fail "Envoy admin not reachable — pod may still be starting"
echo "    Admin reachable"

echo "[2/4] Checking WASM filter is configured in Envoy..."
CONFIG=$(kubectl exec -n "$NS" "$ENVOY_POD" -- wget -qO- localhost:9901/config_dump 2>/dev/null)
echo "$CONFIG" | grep -q "dojo_path_logger" || \
  fail "dojo_path_logger WASM filter not found in config — ensure envoy-wasm-config ConfigMap is applied"
echo "    WASM filter config found"

echo "[3/4] Sending a test request to trigger the WASM filter..."
kubectl exec -n "$NS" "$ENVOY_POD" -- wget -qO- localhost:10000/dojo-wasm-test >/dev/null 2>&1 || true

echo "[4/4] Checking Envoy logs for WASM path logger output..."
LOGS=$(kubectl logs -n "$NS" "$ENVOY_POD" --tail=50 2>/dev/null || echo "")
echo "$LOGS" | grep -q "dojo-wasm" || \
  fail "[dojo-wasm] log line not found — ensure the WASM filter.wasm is built and pushed to the wasm-filter ConfigMap, and Envoy has been restarted"
echo "    [dojo-wasm] log line found in Envoy logs"

echo ""
echo "All checks passed. Submit this flag in the platform:"
echo ""
echo "    $FLAG"
