#!/usr/bin/env bash
# verify.sh for 04-lua-header-injection
# Sends a request WITHOUT x-request-id; checks the echo-server body contains the header.
set -uo pipefail

NS="dojo-envoy"
FLAG='KUBE{lua_filter_injects_request_id}'

fail() { echo "FAIL: $1" >&2; exit 1; }

ENVOY_POD=$(kubectl get pod -n "$NS" -l app=envoy-lua -o jsonpath='{.items[0].metadata.name}' 2>/dev/null || echo "")
[ -n "$ENVOY_POD" ] || fail "No envoy-lua pod found in namespace $NS — run setup.sh first"

echo "[1/3] Checking Envoy admin is reachable..."
kubectl exec -n "$NS" "$ENVOY_POD" -- wget -qO- localhost:9901/ready >/dev/null 2>&1 || \
  fail "Envoy admin not reachable"
echo "    Admin reachable"

echo "[2/3] Checking Lua filter has actual header mutation code..."
CONFIG=$(kubectl exec -n "$NS" "$ENVOY_POD" -- wget -qO- localhost:9901/config_dump 2>/dev/null)
echo "$CONFIG" | grep -qE 'headers\(\):(add|set)\(' || \
  fail "Lua script does not add or set headers — write actual Lua code that calls request_handle:headers():add(...) and restart Envoy"
echo "    Lua filter has header mutation code"

echo "[3/3] Sending request without x-request-id header; checking echo response contains it..."
BODY=$(kubectl exec -n "$NS" "$ENVOY_POD" -- wget -qO- localhost:10000/ 2>/dev/null || echo "")
echo "$BODY" | grep -qi "x-request-id" || \
  fail "x-request-id not found in echo-server response body — the Lua filter must add it when absent"
echo "    x-request-id found in echo-server response body"

echo ""
echo "All checks passed. Submit this flag in the platform:"
echo ""
echo "    $FLAG"
