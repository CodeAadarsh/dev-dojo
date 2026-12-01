#!/usr/bin/env bash
set -uo pipefail

NAMESPACE="dojo-sre-slo"
fail() { echo "FAIL: $1" >&2; exit 1; }
pass() { echo "    [PASS] $1"; }

echo "==> Verifying: SLO Burn Rate Alerting"

kubectl get namespace "$NAMESPACE" > /dev/null 2>&1 || fail "Namespace $NAMESPACE not found — run setup.sh first"

# Check PrometheusRule exists
kubectl get prometheusrule sre-slo-burn-rate -n "$NAMESPACE" > /dev/null 2>&1 || \
  fail "PrometheusRule 'sre-slo-burn-rate' not found in namespace $NAMESPACE"
pass "PrometheusRule sre-slo-burn-rate exists"

# Extract the full rule spec as a single string for grep-based checks
RULE_SPEC=$(kubectl get prometheusrule sre-slo-burn-rate -n "$NAMESPACE" -o jsonpath='{.spec}' 2>/dev/null)

# Check HighErrorBudgetBurn alert exists
echo "$RULE_SPEC" | grep -q "HighErrorBudgetBurn" || \
  fail "Alert 'HighErrorBudgetBurn' not found in PrometheusRule spec"
pass "HighErrorBudgetBurn alert present"

# Check MediumErrorBudgetBurn alert exists
echo "$RULE_SPEC" | grep -q "MediumErrorBudgetBurn" || \
  fail "Alert 'MediumErrorBudgetBurn' not found in PrometheusRule spec"
pass "MediumErrorBudgetBurn alert present"

# Check fast burn rate threshold (14.4 * 0.001 = 0.0144) is referenced
echo "$RULE_SPEC" | grep -q "ratio_rate1h" || \
  fail "1h window metric (ratio_rate1h) not found in alert expressions"
pass "1h window (ratio_rate1h) referenced"

# Check slow burn rate threshold references 6h window
echo "$RULE_SPEC" | grep -q "ratio_rate6h" || \
  fail "6h window metric (ratio_rate6h) not found in alert expressions"
pass "6h window (ratio_rate6h) referenced"

# Check 0.0144 (14.4 * 0.001) appears in the spec for fast burn
echo "$RULE_SPEC" | grep -q "0.0144" || \
  fail "Fast burn rate threshold 0.0144 (14.4 * 0.001) not found in expressions"
pass "Fast burn rate threshold 0.0144 present"

# Check 0.006 (6 * 0.001) appears in the spec for slow burn
echo "$RULE_SPEC" | grep -q "0.006" || \
  fail "Slow burn rate threshold 0.006 (6 * 0.001) not found in expressions"
pass "Slow burn rate threshold 0.006 present"

# Check severity labels
echo "$RULE_SPEC" | grep -q "critical" || \
  fail "severity: critical label not found in PrometheusRule"
pass "severity: critical label present"

echo "$RULE_SPEC" | grep -q "warning" || \
  fail "severity: warning label not found in PrometheusRule"
pass "severity: warning label present"

# Read flag
FLAG_B64=$(kubectl get configmap slo-challenge-reward -n "$NAMESPACE" -o jsonpath='{.data.flag_b64}' 2>/dev/null)
[ -n "$FLAG_B64" ] || fail "slo-challenge-reward ConfigMap not found — run setup.sh first"
FLAG=$(printf '%s' "$FLAG_B64" | base64 -d)

echo ""
echo "==> All checks passed. Multi-window burn rate alerting correctly configured."
echo ""
echo "$FLAG"
