#!/usr/bin/env bash
set -uo pipefail

NAMESPACE="dojo-sre-oncall"
fail() { echo "FAIL: $1" >&2; exit 1; }
pass() { echo "    [PASS] $1"; }

echo "==> Verifying: Grafana OnCall Setup"

kubectl get namespace "$NAMESPACE" > /dev/null 2>&1 || fail "Namespace $NAMESPACE not found — run setup.sh first"

# Check oncall-schedule ConfigMap
kubectl get configmap oncall-schedule -n "$NAMESPACE" > /dev/null 2>&1 || \
  fail "ConfigMap 'oncall-schedule' not found in $NAMESPACE"
pass "ConfigMap oncall-schedule exists"

SCHED=$(kubectl get configmap oncall-schedule -n "$NAMESPACE" -o jsonpath='{.data}' 2>/dev/null)
echo "$SCHED" | grep -q "schedule_name" || fail "oncall-schedule missing field: schedule_name"
echo "$SCHED" | grep -q "rotation_type" || fail "oncall-schedule missing field: rotation_type"
echo "$SCHED" | grep -q "members" || fail "oncall-schedule missing field: members"
pass "oncall-schedule has required fields (schedule_name, rotation_type, members)"

# Check oncall-escalation-chain ConfigMap
kubectl get configmap oncall-escalation-chain -n "$NAMESPACE" > /dev/null 2>&1 || \
  fail "ConfigMap 'oncall-escalation-chain' not found in $NAMESPACE"
pass "ConfigMap oncall-escalation-chain exists"

CHAIN=$(kubectl get configmap oncall-escalation-chain -n "$NAMESPACE" -o jsonpath='{.data}' 2>/dev/null)
echo "$CHAIN" | grep -q "chain_name" || fail "oncall-escalation-chain missing field: chain_name"
echo "$CHAIN" | grep -q "step_1" || fail "oncall-escalation-chain missing field: step_1"
echo "$CHAIN" | grep -q "step_2" || fail "oncall-escalation-chain missing field: step_2"
echo "$CHAIN" | grep -q "step_1_wait_minutes" || fail "oncall-escalation-chain missing field: step_1_wait_minutes"
pass "oncall-escalation-chain has required fields (chain_name, steps, wait times)"

# Check oncall-webhook-integration ConfigMap
kubectl get configmap oncall-webhook-integration -n "$NAMESPACE" > /dev/null 2>&1 || \
  fail "ConfigMap 'oncall-webhook-integration' not found in $NAMESPACE"
pass "ConfigMap oncall-webhook-integration exists"

WEBHOOK=$(kubectl get configmap oncall-webhook-integration -n "$NAMESPACE" -o jsonpath='{.data}' 2>/dev/null)
echo "$WEBHOOK" | grep -q "integration_name" || fail "oncall-webhook-integration missing field: integration_name"
echo "$WEBHOOK" | grep -q "integration_type" || fail "oncall-webhook-integration missing field: integration_type"
echo "$WEBHOOK" | grep -q "url_path" || fail "oncall-webhook-integration missing field: url_path"
pass "oncall-webhook-integration has required fields (integration_name, integration_type, url_path)"

# Verify rotation_type is weekly (or similar cadence)
ROTATION=$(kubectl get configmap oncall-schedule -n "$NAMESPACE" -o jsonpath='{.data.rotation_type}' 2>/dev/null)
echo "$ROTATION" | grep -qiE "weekly|7d|7-day" || \
  fail "rotation_type should be 'weekly' (got: $ROTATION)"
pass "Rotation type is weekly"

# Read flag
FLAG_B64=$(kubectl get configmap oncall-challenge-reward -n "$NAMESPACE" -o jsonpath='{.data.flag_b64}' 2>/dev/null)
[ -n "$FLAG_B64" ] || fail "oncall-challenge-reward ConfigMap not found — run setup.sh first"
FLAG=$(printf '%s' "$FLAG_B64" | base64 -d)

echo ""
echo "==> OnCall schedule, escalation chain, and webhook integration all configured."
echo ""
echo "$FLAG"
