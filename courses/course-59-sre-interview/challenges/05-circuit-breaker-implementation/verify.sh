#!/usr/bin/env bash
set -uo pipefail

NAMESPACE="dojo-sre-cb"
fail() { echo "FAIL: $1" >&2; exit 1; }
pass() { echo "    [PASS] $1"; }

echo "==> Verifying: Circuit Breaker Implementation"

kubectl get namespace "$NAMESPACE" > /dev/null 2>&1 || fail "Namespace $NAMESPACE not found — run setup.sh first"

kubectl get destinationrule flaky-service-cb -n "$NAMESPACE" > /dev/null 2>&1 || \
  fail "DestinationRule 'flaky-service-cb' not found in namespace $NAMESPACE"
pass "DestinationRule flaky-service-cb exists"

DR_SPEC=$(kubectl get destinationrule flaky-service-cb -n "$NAMESPACE" -o jsonpath='{.spec}' 2>/dev/null)

# Check host
echo "$DR_SPEC" | grep -q "flaky-service" || \
  fail "DestinationRule host must reference 'flaky-service'"
pass "Host references flaky-service"

# Check outlier detection section
echo "$DR_SPEC" | grep -q "outlierDetection" || \
  fail "outlierDetection not found in DestinationRule spec"
pass "outlierDetection section present"

# Check consecutive errors threshold = 5
# Support both consecutiveGatewayErrors and consecutive5xxErrors
DR_SPEC_FULL=$(kubectl get destinationrule flaky-service-cb -n "$NAMESPACE" -o jsonpath='{.spec.trafficPolicy.outlierDetection}' 2>/dev/null)
echo "$DR_SPEC_FULL" | grep -q '"consecutiveGatewayErrors":5\|"consecutive5xxErrors":5\|"consecutiveErrors":5' || \
  fail "consecutiveGatewayErrors (or consecutive5xxErrors) must be 5. Got: $DR_SPEC_FULL"
pass "consecutiveGatewayErrors: 5 configured"

# Check maxEjectionPercent = 100
echo "$DR_SPEC_FULL" | grep -q '"maxEjectionPercent":100' || \
  fail "maxEjectionPercent must be 100. Got: $DR_SPEC_FULL"
pass "maxEjectionPercent: 100 configured"

# Check connectionPool
echo "$DR_SPEC" | grep -q "connectionPool" || \
  fail "connectionPool not found — configure TCP and HTTP connection pool limits"
pass "connectionPool section present"

# Read flag
FLAG_B64=$(kubectl get configmap cb-challenge-reward -n "$NAMESPACE" -o jsonpath='{.data.flag_b64}' 2>/dev/null)
[ -n "$FLAG_B64" ] || fail "cb-challenge-reward ConfigMap not found — run setup.sh first"
FLAG=$(printf '%s' "$FLAG_B64" | base64 -d)

echo ""
echo "==> Circuit breaker configured correctly. Cascading failure protection active."
echo ""
echo "$FLAG"
