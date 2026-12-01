#!/usr/bin/env bash
set -uo pipefail

NAMESPACE="dojo-sre-mwslo"
fail() { echo "FAIL: $1" >&2; exit 1; }
pass() { echo "    [PASS] $1"; }

echo "==> Verifying: Full Multi-Window SLO System"

kubectl get namespace "$NAMESPACE" > /dev/null 2>&1 || fail "Namespace $NAMESPACE not found — run setup.sh first"

# Check PrometheusRule exists
kubectl get prometheusrule checkout-api-slo-alerts -n "$NAMESPACE" > /dev/null 2>&1 || \
  fail "PrometheusRule 'checkout-api-slo-alerts' not found in $NAMESPACE"
pass "PrometheusRule checkout-api-slo-alerts exists"

PR_SPEC=$(kubectl get prometheusrule checkout-api-slo-alerts -n "$NAMESPACE" -o jsonpath='{.spec}' 2>/dev/null)

# Check all four alert names
echo "$PR_SPEC" | grep -q "CheckoutHighBurn1h" || \
  fail "Alert 'CheckoutHighBurn1h' not found"
pass "Alert CheckoutHighBurn1h present"

echo "$PR_SPEC" | grep -q "CheckoutHighBurn6h" || \
  fail "Alert 'CheckoutHighBurn6h' not found"
pass "Alert CheckoutHighBurn6h present"

echo "$PR_SPEC" | grep -q "CheckoutMediumBurn3d" || \
  fail "Alert 'CheckoutMediumBurn3d' not found"
pass "Alert CheckoutMediumBurn3d present"

echo "$PR_SPEC" | grep -q "CheckoutSlowBurn30d" || \
  fail "Alert 'CheckoutSlowBurn30d' not found"
pass "Alert CheckoutSlowBurn30d present"

# Check all four window metrics
echo "$PR_SPEC" | grep -q "ratio_rate1h" || fail "1h window metric not referenced"
pass "1h window (ratio_rate1h) referenced"

echo "$PR_SPEC" | grep -q "ratio_rate6h" || fail "6h window metric not referenced"
pass "6h window (ratio_rate6h) referenced"

echo "$PR_SPEC" | grep -q "ratio_rate3d" || fail "3d window metric not referenced"
pass "3d window (ratio_rate3d) referenced"

echo "$PR_SPEC" | grep -q "ratio_rate30d" || fail "30d window metric not referenced"
pass "30d window (ratio_rate30d) referenced"

# Check all four thresholds
echo "$PR_SPEC" | grep -q "0.0144" || fail "Threshold 0.0144 (14.4x burn) not found"
pass "Threshold 0.0144 (1h fast burn) present"

echo "$PR_SPEC" | grep -q "0.006" || fail "Threshold 0.006 (6x burn) not found"
pass "Threshold 0.006 (6h medium burn) present"

echo "$PR_SPEC" | grep -q "0.003" || fail "Threshold 0.003 (3x burn) not found"
pass "Threshold 0.003 (3d slow burn) present"

# 0.001 for the 30d window (burn rate = 1)
echo "$PR_SPEC" | grep -q "0.001" || fail "Threshold 0.001 (1x burn, 30d) not found"
pass "Threshold 0.001 (30d baseline burn) present"

# Check severity labels
echo "$PR_SPEC" | grep -q "critical" || fail "severity: critical not found"
pass "severity: critical present"

echo "$PR_SPEC" | grep -q "warning" || fail "severity: warning not found"
pass "severity: warning present"

# Check Grafana dashboard ConfigMap
kubectl get configmap checkout-api-slo-dashboard -n "$NAMESPACE" > /dev/null 2>&1 || \
  fail "ConfigMap 'checkout-api-slo-dashboard' not found in $NAMESPACE"
pass "ConfigMap checkout-api-slo-dashboard exists"

# Check dashboard.json key exists
DASH_JSON=$(kubectl get configmap checkout-api-slo-dashboard -n "$NAMESPACE" \
  -o jsonpath='{.data.dashboard\.json}' 2>/dev/null)
[ -n "$DASH_JSON" ] || fail "ConfigMap missing key 'dashboard.json'"
pass "ConfigMap has key dashboard.json"

# Check it contains the expected title
echo "$DASH_JSON" | grep -q "Checkout API SLO" || \
  fail "dashboard.json does not contain title 'Checkout API SLO'"
pass "dashboard.json contains title 'Checkout API SLO'"

# Read flag
FLAG_B64=$(kubectl get configmap mwslo-challenge-reward -n "$NAMESPACE" -o jsonpath='{.data.flag_b64}' 2>/dev/null)
[ -n "$FLAG_B64" ] || fail "mwslo-challenge-reward ConfigMap not found — run setup.sh first"
FLAG=$(printf '%s' "$FLAG_B64" | base64 -d)

echo ""
echo "==> Full multi-window SLO system verified. All four burn rate windows active."
echo ""
echo "$FLAG"
