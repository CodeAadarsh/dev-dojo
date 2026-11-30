#!/usr/bin/env bash
# verify.sh for 06-argocd-notifications
# Checks that argocd-notifications-cm has a valid trigger and template
# for sync failure notifications.
set -uo pipefail

NS="dojo-argocd"
CM="argocd-notifications-cm"

fail() { echo "FAIL: $1" >&2; exit 1; }

command -v kubectl >/dev/null 2>&1 || fail "kubectl not found"

ctx=$(kubectl config current-context 2>/dev/null || echo "none")
if [ "$ctx" != "kind-dojo" ]; then
  echo "WARNING: current context is '$ctx', expected 'kind-dojo'"
fi

# ── Check 1: ConfigMap exists ─────────────────────────────────────────────────
echo "[1/5] Checking argocd-notifications-cm exists in ${NS}..."
kubectl get cm "$CM" -n "$NS" >/dev/null 2>&1 || \
  fail "ConfigMap '${CM}' not found — run setup.sh first"
echo "    ConfigMap found"

# ── Check 2: trigger.on-sync-failed key exists and is not empty ──────────────
echo "[2/5] Checking trigger.on-sync-failed key exists..."
trigger=$(kubectl get cm "$CM" -n "$NS" \
  -o jsonpath='{.data.trigger\.on-sync-failed}' 2>/dev/null || echo "")
[ -n "$trigger" ] || \
  fail "ConfigMap '${CM}' has no 'trigger.on-sync-failed' key. Add it via kubectl edit or kubectl patch."
echo "    trigger.on-sync-failed found"

# ── Check 3: trigger references a sync failure condition ─────────────────────
echo "[3/5] Checking trigger references sync failure phase..."
echo "$trigger" | grep -q "Failed\|Error" || \
  fail "trigger.on-sync-failed does not reference 'Failed' or 'Error' phase. The when clause must check app.status.operationState.phase."
echo "    trigger references sync failure condition"

# ── Check 4: template.app-sync-failed key exists and is not empty ────────────
echo "[4/5] Checking template.app-sync-failed key exists..."
template=$(kubectl get cm "$CM" -n "$NS" \
  -o jsonpath='{.data.template\.app-sync-failed}' 2>/dev/null || echo "")
[ -n "$template" ] || \
  fail "ConfigMap '${CM}' has no 'template.app-sync-failed' key. Add a notification template."
echo "    template.app-sync-failed found"

# ── Check 5: A webhook service or slack service is configured ─────────────────
echo "[5/5] Checking a notification service (webhook or slack) is configured..."
webhook_svc=$(kubectl get cm "$CM" -n "$NS" \
  -o jsonpath='{.data}' 2>/dev/null | grep -c 'service\.' || echo "0")
[ "$webhook_svc" -ge 1 ] || \
  fail "No notification service configured in '${CM}'. Add a 'service.webhook.<name>:' or 'service.slack:' key."
echo "    At least one notification service configured"

echo ""
echo "All checks passed. Submit this flag in the platform:"
echo ""
echo 'KUBE{notifications_webhook_on_sync_failure}'
