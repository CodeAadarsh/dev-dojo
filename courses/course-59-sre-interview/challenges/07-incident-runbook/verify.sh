#!/usr/bin/env bash
set -uo pipefail

NAMESPACE="dojo-sre-loki"
WORK_DIR="$HOME/.kube-dojo-work/sre-interview/07-incident-runbook"
RUNBOOK="$WORK_DIR/runbook.md"
fail() { echo "FAIL: $1" >&2; exit 1; }
pass() { echo "    [PASS] $1"; }

echo "==> Verifying: Incident Runbook — Loki PVC Fix"

kubectl get namespace "$NAMESPACE" > /dev/null 2>&1 || fail "Namespace $NAMESPACE not found — run setup.sh first"

# Check runbook exists
[ -f "$RUNBOOK" ] || fail "runbook.md not found at $RUNBOOK — write your runbook first"
pass "runbook.md exists"

# Check required sections
grep -q "## Symptoms" "$RUNBOOK" || \
  fail "Required section '## Symptoms' not found in runbook.md"
pass "Section: Symptoms present"

grep -q "## Diagnosis" "$RUNBOOK" || \
  fail "Required section '## Diagnosis' not found in runbook.md"
pass "Section: Diagnosis present"

grep -q "## Root Cause" "$RUNBOOK" || \
  fail "Required section '## Root Cause' not found in runbook.md"
pass "Section: Root Cause present"

grep -q "## Fix" "$RUNBOOK" || \
  fail "Required section '## Fix' not found in runbook.md"
pass "Section: Fix present"

grep -q "## Prevention" "$RUNBOOK" || \
  fail "Required section '## Prevention' not found in runbook.md"
pass "Section: Prevention present"

# Check PVC exists and is Bound
PVC_STATUS=$(kubectl get pvc loki-storage -n "$NAMESPACE" -o jsonpath='{.status.phase}' 2>/dev/null || echo "")
[ -n "$PVC_STATUS" ] || fail "PVC 'loki-storage' not found in namespace $NAMESPACE — create the PVC first"
[ "$PVC_STATUS" = "Bound" ] || fail "PVC 'loki-storage' is in phase '$PVC_STATUS', expected 'Bound' — does the cluster have a default StorageClass?"
pass "PVC loki-storage is Bound"

# Check Loki pod is Running
LOKI_STATUS=$(kubectl get pod -n "$NAMESPACE" -l app=loki \
  -o jsonpath='{.items[0].status.phase}' 2>/dev/null || echo "")
[ -n "$LOKI_STATUS" ] || fail "No Loki pod found in namespace $NAMESPACE — run setup.sh first"
[ "$LOKI_STATUS" = "Running" ] || fail "Loki pod is in phase '$LOKI_STATUS', expected 'Running' — wait longer or check pod events"
pass "Loki pod is Running"

# Read flag
FLAG_B64=$(kubectl get configmap loki-challenge-reward -n "$NAMESPACE" -o jsonpath='{.data.flag_b64}' 2>/dev/null)
[ -n "$FLAG_B64" ] || fail "loki-challenge-reward ConfigMap not found — run setup.sh first"
FLAG=$(printf '%s' "$FLAG_B64" | base64 -d)

echo ""
echo "==> PVC bound, Loki Running, runbook complete."
echo ""
echo "$FLAG"
