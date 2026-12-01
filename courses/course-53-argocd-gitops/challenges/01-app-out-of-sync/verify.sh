#!/usr/bin/env bash
# verify.sh for 01-app-out-of-sync
# Checks that the guestbook Application is Synced and Healthy.
set -uo pipefail

NS="dojo-argocd"
APP_NS="dojo-guestbook"

fail() { echo "FAIL: $1" >&2; exit 1; }

command -v kubectl >/dev/null 2>&1 || fail "kubectl not found"

ctx=$(kubectl config current-context 2>/dev/null || echo "none")
if [ "$ctx" != "kind-dojo" ]; then
  echo "WARNING: current context is '$ctx', expected 'kind-dojo'"
fi

# ── Check 1: Application exists ───────────────────────────────────────────────
echo "[1/4] Checking guestbook Application exists in ${NS}..."
kubectl get app guestbook -n "$NS" >/dev/null 2>&1 || \
  fail "Application 'guestbook' not found in ${NS} — run setup.sh first"
echo "    Application found"

# ── Check 2: Sync status is Synced ────────────────────────────────────────────
echo "[2/4] Checking sync status..."
sync_status=$(kubectl get app guestbook -n "$NS" -o jsonpath='{.status.sync.status}')
[ "$sync_status" = "Synced" ] || \
  fail "Application sync status is '${sync_status}', expected 'Synced'. Trigger a sync and wait for it to complete."
echo "    Sync status: Synced"

# ── Check 3: Health status is Healthy ────────────────────────────────────────
echo "[3/4] Checking health status..."
health_status=$(kubectl get app guestbook -n "$NS" -o jsonpath='{.status.health.status}')
[ "$health_status" = "Healthy" ] || \
  fail "Application health is '${health_status}', expected 'Healthy'. Wait for Pods to become ready."
echo "    Health status: Healthy"

# ── Check 4: Replica count matches Git (1) ───────────────────────────────────
echo "[4/4] Checking guestbook-ui Deployment has correct replica count (1)..."
replicas=$(kubectl get deployment guestbook-ui -n "$APP_NS" -o jsonpath='{.spec.replicas}' 2>/dev/null || echo "0")
[ "$replicas" = "1" ] || \
  fail "guestbook-ui has ${replicas} replicas, expected 1. The drift was not fully corrected by the sync."
echo "    Replica count: 1 (matches Git)"

echo ""
echo "All checks passed. Submit this flag in the platform:"
echo ""
echo 'KUBE{gitops_sync_heals_drift}'
