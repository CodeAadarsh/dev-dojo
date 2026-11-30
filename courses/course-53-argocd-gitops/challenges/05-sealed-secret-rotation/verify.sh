#!/usr/bin/env bash
# verify.sh for 05-sealed-secret-rotation
# Checks that the Sealed Secrets controller is running and that the
# app-credentials Secret was decrypted into the target namespace.
set -uo pipefail

CONTROLLER_NS="dojo-sealed-secrets"
TARGET_NS="dojo-argocd"
SECRET_NAME="app-credentials"

fail() { echo "FAIL: $1" >&2; exit 1; }

command -v kubectl >/dev/null 2>&1 || fail "kubectl not found"

ctx=$(kubectl config current-context 2>/dev/null || echo "none")
if [ "$ctx" != "kind-dojo" ]; then
  echo "WARNING: current context is '$ctx', expected 'kind-dojo'"
fi

# ── Check 1: Sealed Secrets controller is running ────────────────────────────
echo "[1/4] Checking Sealed Secrets controller is running in ${CONTROLLER_NS}..."
kubectl get deployment sealed-secrets-controller -n "$CONTROLLER_NS" >/dev/null 2>&1 || \
  fail "sealed-secrets-controller Deployment not found in ${CONTROLLER_NS} — run setup.sh first"
ready=$(kubectl get deployment sealed-secrets-controller -n "$CONTROLLER_NS" \
  -o jsonpath='{.status.readyReplicas}')
[ "${ready:-0}" -ge 1 ] || \
  fail "sealed-secrets-controller has 0 ready replicas — wait for it to start"
echo "    Controller running (${ready} ready replica)"

# ── Check 2: SealedSecret exists in the cluster ───────────────────────────────
echo "[2/4] Checking SealedSecret '${SECRET_NAME}' exists in ${TARGET_NS}..."
kubectl get sealedsecret "$SECRET_NAME" -n "$TARGET_NS" >/dev/null 2>&1 || \
  fail "SealedSecret '${SECRET_NAME}' not found in ${TARGET_NS}. Apply your sealed YAML: kubectl apply -f app-credentials-sealed.yaml"
echo "    SealedSecret found"

# ── Check 3: Decrypted Secret exists ─────────────────────────────────────────
echo "[3/4] Checking that the controller decrypted the SealedSecret into a Kubernetes Secret..."
kubectl get secret "$SECRET_NAME" -n "$TARGET_NS" >/dev/null 2>&1 || \
  fail "Secret '${SECRET_NAME}' not found in ${TARGET_NS} — the controller may not have decrypted it yet. Check controller logs: kubectl logs -n ${CONTROLLER_NS} deployment/sealed-secrets-controller"
echo "    Secret '${SECRET_NAME}' exists in ${TARGET_NS}"

# ── Check 4: Secret has the password key ─────────────────────────────────────
echo "[4/4] Checking Secret has the 'password' key..."
pass_data=$(kubectl get secret "$SECRET_NAME" -n "$TARGET_NS" \
  -o jsonpath='{.data.password}' 2>/dev/null || echo "")
[ -n "$pass_data" ] || \
  fail "Secret '${SECRET_NAME}' exists but has no 'password' key. Make sure you sealed a Secret with stringData.password set."
echo "    'password' key present (value is base64-encoded in cluster, decrypted from SealedSecret)"

echo ""
echo "All checks passed. Submit this flag in the platform:"
echo ""
echo 'KUBE{sealed_secret_encrypted_at_rest_in_git}'
