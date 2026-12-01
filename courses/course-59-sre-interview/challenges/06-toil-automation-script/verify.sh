#!/usr/bin/env bash
set -uo pipefail

NAMESPACE="dojo-sre-toil"
WORK_DIR="$HOME/.kube-dojo-work/sre-interview/06-toil-automation-script"
SCRIPT="$WORK_DIR/rotate_labels.sh"
fail() { echo "FAIL: $1" >&2; exit 1; }
pass() { echo "    [PASS] $1"; }

echo "==> Verifying: Toil Automation Script"

kubectl get namespace "$NAMESPACE" > /dev/null 2>&1 || fail "Namespace $NAMESPACE not found — run setup.sh first"
[ -f "$SCRIPT" ] || fail "Script not found at $SCRIPT — write your automation script first"
pass "Script file exists"

# Count pods with new-version label
LABELED_COUNT=$(kubectl get pods -n "$NAMESPACE" -l "app=worker,release-version=new-version" \
  --no-headers 2>/dev/null | wc -l | tr -d ' ')

TOTAL_COUNT=$(kubectl get pods -n "$NAMESPACE" -l "app=worker" \
  --no-headers 2>/dev/null | wc -l | tr -d ' ')

[ "$TOTAL_COUNT" -ge 50 ] || fail "Expected 50 worker pods, found $TOTAL_COUNT — run setup.sh first and wait for pods to start"

if [ "$LABELED_COUNT" -ge 50 ]; then
  pass "All 50 pods have label release-version=new-version ($LABELED_COUNT/$TOTAL_COUNT)"
else
  fail "Only $LABELED_COUNT/$TOTAL_COUNT pods have release-version=new-version — run your script first"
fi

# Confirm no pods still have old-release
OLD_COUNT=$(kubectl get pods -n "$NAMESPACE" -l "app=worker,release-version=old-release" \
  --no-headers 2>/dev/null | wc -l | tr -d ' ')

if [ "$OLD_COUNT" -gt 0 ]; then
  fail "$OLD_COUNT pods still have release-version=old-release — ensure --overwrite is used"
fi
pass "No pods remain with old-release label"

# Read flag
FLAG_B64=$(kubectl get configmap toil-challenge-reward -n "$NAMESPACE" -o jsonpath='{.data.flag_b64}' 2>/dev/null)
[ -n "$FLAG_B64" ] || fail "toil-challenge-reward ConfigMap not found — run setup.sh first"
FLAG=$(printf '%s' "$FLAG_B64" | base64 -d)

echo ""
echo "==> All 50 pods labeled. Toil eliminated."
echo ""
echo "$FLAG"
