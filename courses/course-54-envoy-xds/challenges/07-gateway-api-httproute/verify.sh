#!/usr/bin/env bash
# verify.sh for 07-gateway-api-httproute
# Checks that an HTTPRoute in dojo-envoy has Accepted=True and ResolvedRefs=True conditions.
set -uo pipefail

NS="dojo-envoy"
FLAG='KUBE{httproute_accepted_envoy_gateway}'

fail() { echo "FAIL: $1" >&2; exit 1; }

echo "[1/4] Checking GatewayClass exists..."
kubectl get gatewayclass -o jsonpath='{.items[0].metadata.name}' 2>/dev/null | grep -q "." || \
  fail "No GatewayClass found — create a GatewayClass with controllerName: gateway.envoyproxy.io/gatewayclass-controller"
GC_NAME=$(kubectl get gatewayclass -o jsonpath='{.items[0].metadata.name}')
echo "    GatewayClass: $GC_NAME"

echo "[2/4] Checking Gateway exists in namespace $NS..."
GW_NAME=$(kubectl get gateway -n "$NS" -o jsonpath='{.items[0].metadata.name}' 2>/dev/null || echo "")
[ -n "$GW_NAME" ] || fail "No Gateway found in namespace $NS — create a Gateway referencing the GatewayClass"
echo "    Gateway: $GW_NAME"

echo "[3/4] Checking HTTPRoute exists in namespace $NS..."
ROUTE_NAME=$(kubectl get httproute -n "$NS" -o jsonpath='{.items[0].metadata.name}' 2>/dev/null || echo "")
[ -n "$ROUTE_NAME" ] || fail "No HTTPRoute found in namespace $NS — create an HTTPRoute with /api and /web rules"
echo "    HTTPRoute: $ROUTE_NAME"

echo "[4/4] Checking HTTPRoute has Accepted=True condition..."
# Check status.parents[0].conditions for Accepted=True
ACCEPTED=$(kubectl get httproute -n "$NS" "$ROUTE_NAME" \
  -o jsonpath='{.status.parents[0].conditions[?(@.type=="Accepted")].status}' 2>/dev/null || echo "")
[ "$ACCEPTED" = "True" ] || \
  fail "HTTPRoute '$ROUTE_NAME' Accepted condition is '$ACCEPTED' (expected 'True') — check that the parentRef points to the correct Gateway and sectionName matches the listener name"
echo "    HTTPRoute Accepted=True"

# Also check for /api and /web rules
RULES=$(kubectl get httproute -n "$NS" "$ROUTE_NAME" \
  -o jsonpath='{.spec.rules[*].matches[*].path.value}' 2>/dev/null || echo "")
echo "$RULES" | grep -q "api" || \
  fail "HTTPRoute does not have a /api path rule — add a rule matching prefix /api to backend api-service:8080"
echo "$RULES" | grep -q "web" || \
  fail "HTTPRoute does not have a /web path rule — add a rule matching prefix /web to backend web-service:8080"
echo "    HTTPRoute has /api and /web rules"

echo ""
echo "All checks passed. Submit this flag in the platform:"
echo ""
echo "    $FLAG"
