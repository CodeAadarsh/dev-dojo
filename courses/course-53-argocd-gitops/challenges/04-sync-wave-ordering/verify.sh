#!/usr/bin/env bash
# verify.sh for 04-sync-wave-ordering
# Checks that sync-wave annotations are set correctly on Job and Deployment.
set -uo pipefail

NS="dojo-wave"

fail() { echo "FAIL: $1" >&2; exit 1; }

command -v kubectl >/dev/null 2>&1 || fail "kubectl not found"

ctx=$(kubectl config current-context 2>/dev/null || echo "none")
if [ "$ctx" != "kind-dojo" ]; then
  echo "WARNING: current context is '$ctx', expected 'kind-dojo'"
fi

# ── Check 1: Namespace and resources exist ────────────────────────────────────
echo "[1/5] Checking namespace and resources exist..."
kubectl get namespace "$NS" >/dev/null 2>&1 || \
  fail "Namespace '${NS}' not found — run setup.sh first"
kubectl get job db-migrate -n "$NS" >/dev/null 2>&1 || \
  fail "Job 'db-migrate' not found in ${NS} — run setup.sh first"
kubectl get deployment app -n "$NS" >/dev/null 2>&1 || \
  fail "Deployment 'app' not found in ${NS} — run setup.sh first"
echo "    Namespace and resources found"

# ── Check 2: Job db-migrate has sync-wave annotation ─────────────────────────
echo "[2/5] Checking Job 'db-migrate' has argocd.argoproj.io/sync-wave annotation..."
job_wave=$(kubectl get job db-migrate -n "$NS" \
  -o jsonpath='{.metadata.annotations.argocd\.argoproj\.io/sync-wave}' 2>/dev/null || echo "")
[ -n "$job_wave" ] || \
  fail "Job 'db-migrate' has no argocd.argoproj.io/sync-wave annotation. Add: kubectl annotate job db-migrate -n ${NS} argocd.argoproj.io/sync-wave='-1'"
echo "    Job wave annotation: '${job_wave}'"

# ── Check 3: Job wave is negative (before wave 0) ────────────────────────────
echo "[3/5] Checking Job wave is a negative number (runs before wave 0)..."
# Validate it's a valid integer
echo "$job_wave" | grep -qE '^-[0-9]+$' || \
  fail "Job sync-wave '${job_wave}' is not a negative integer. The migration Job must run before wave 0 (use a negative wave like -1 or -2)."
echo "    Job wave ${job_wave} is correctly negative"

# ── Check 4: Deployment app has sync-wave annotation ─────────────────────────
echo "[4/5] Checking Deployment 'app' has argocd.argoproj.io/sync-wave annotation..."
deploy_wave=$(kubectl get deployment app -n "$NS" \
  -o jsonpath='{.metadata.annotations.argocd\.argoproj\.io/sync-wave}' 2>/dev/null || echo "")
[ -n "$deploy_wave" ] || \
  fail "Deployment 'app' has no argocd.argoproj.io/sync-wave annotation. Add: kubectl annotate deployment app -n ${NS} argocd.argoproj.io/sync-wave='1'"
echo "    Deployment wave annotation: '${deploy_wave}'"

# ── Check 5: Deployment wave is greater than Job wave ────────────────────────
echo "[5/5] Checking Deployment wave is greater than Job wave..."
echo "$deploy_wave" | grep -qE '^[0-9]+$' || \
  fail "Deployment sync-wave '${deploy_wave}' is not a positive integer. The Deployment must run after wave 0 (use wave 1 or higher)."

job_wave_num=$job_wave
deploy_wave_num=$deploy_wave
if [ "$deploy_wave_num" -le 0 ]; then
  fail "Deployment wave ${deploy_wave_num} must be > 0 to run after the default wave 0 resources (ConfigMap, Service)"
fi
echo "    Ordering: Job (${job_wave_num}) → ConfigMap/Service (0) → Deployment (${deploy_wave_num})"

echo ""
echo "All checks passed. Submit this flag in the platform:"
echo ""
echo 'KUBE{wave_annotations_order_resource_creation}'
