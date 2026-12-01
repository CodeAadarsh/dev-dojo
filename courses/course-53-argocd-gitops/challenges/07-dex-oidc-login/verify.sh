#!/usr/bin/env bash
# verify.sh for 07-dex-oidc-login
# Checks that argocd-cm has valid dex.config, then extracts and prints the flag
# embedded in the staticClients secret field.
set -uo pipefail

NS="dojo-argocd"

fail() { echo "FAIL: $1" >&2; exit 1; }

command -v kubectl >/dev/null 2>&1 || fail "kubectl not found"

ctx=$(kubectl config current-context 2>/dev/null || echo "none")
if [ "$ctx" != "kind-dojo" ]; then
  echo "WARNING: current context is '$ctx', expected 'kind-dojo'"
fi

# ── Check 1: argocd-cm exists ─────────────────────────────────────────────────
echo "[1/4] Checking argocd-cm exists in ${NS}..."
kubectl get cm argocd-cm -n "$NS" >/dev/null 2>&1 || \
  fail "argocd-cm not found — run setup.sh first"
echo "    argocd-cm found"

# ── Check 2: dex.config field is present ─────────────────────────────────────
echo "[2/4] Checking argocd-cm has dex.config field..."
dex_config=$(kubectl get cm argocd-cm -n "$NS" \
  -o jsonpath='{.data.dex\.config}' 2>/dev/null || echo "")
[ -n "$dex_config" ] || \
  fail "argocd-cm has no dex.config field — run setup.sh first"
echo "    dex.config field found"

# ── Check 3: dex.config has staticClients section ────────────────────────────
echo "[3/4] Checking dex.config contains staticClients..."
echo "$dex_config" | grep -q "staticClients" || \
  fail "dex.config does not contain a staticClients section"
echo "    staticClients section found"

# ── Check 4: Extract the flag from staticClients.secret ──────────────────────
echo "[4/4] Extracting the flag from the staticClients secret field..."
flag=$(echo "$dex_config" | grep 'secret:' | head -1 | awk '{print $2}' | tr -d '"' | tr -d "'")
[ -n "$flag" ] || \
  fail "Could not extract flag from dex.config staticClients.secret field. Make sure setup.sh ran successfully."

echo "$flag" | grep -q "^KUBE{" || \
  fail "Extracted value '${flag}' does not look like a valid KUBE flag. Run setup.sh again."

echo ""
echo "Flag discovered in argocd-cm dex.config staticClients.secret:"
echo ""
echo "$flag"
