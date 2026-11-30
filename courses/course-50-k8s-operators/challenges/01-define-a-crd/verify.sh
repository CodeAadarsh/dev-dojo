#!/usr/bin/env bash
# verify.sh for 01-define-a-crd
# Checks that the Website CRD is applied to kind with correct OpenAPI v3 validation.
# Prints the flag only when all checks pass.
set -uo pipefail

FLAG='KUBE{openapi_schema_guards_the_api}'
NS="dojo-operators"

fail() { echo "FAIL: $1"; exit 1; }

# ── Prerequisite checks ───────────────────────────────────────────────────────
command -v kubectl >/dev/null 2>&1 || fail "kubectl not found"

ctx=$(kubectl config current-context 2>/dev/null || echo "none")
if [ "$ctx" != "kind-dojo" ]; then
  echo "WARNING: current context is '$ctx', expected 'kind-dojo'"
fi

# ── Check 1: CRD exists ───────────────────────────────────────────────────────
echo "[1/4] Checking Website CRD exists..."
kubectl get crd websites.dojo.io >/dev/null 2>&1 || \
  fail "Website CRD not found — apply the CRD first (see setup.sh)"

crd_group=$(kubectl get crd websites.dojo.io -o jsonpath='{.spec.group}')
[ "$crd_group" = "dojo.io" ] || fail "CRD group is '$crd_group', expected 'dojo.io'"
echo "    CRD found in group dojo.io"

# ── Ensure namespace exists ───────────────────────────────────────────────────
kubectl create namespace "$NS" --dry-run=client -o yaml | kubectl apply -f - >/dev/null 2>&1 || true

# ── Cleanup helper ────────────────────────────────────────────────────────────
cleanup() {
  kubectl delete website verify-valid   -n "$NS" --ignore-not-found >/dev/null 2>&1 || true
  kubectl delete website verify-bad-rep -n "$NS" --ignore-not-found >/dev/null 2>&1 || true
  kubectl delete website verify-no-url  -n "$NS" --ignore-not-found >/dev/null 2>&1 || true
}
cleanup

# ── Check 2: Valid Website is accepted ───────────────────────────────────────
echo "[2/4] Testing that a valid Website (replicas=1, url=https://example.com) is accepted..."
if ! kubectl apply -f - >/dev/null 2>&1 <<EOF
apiVersion: dojo.io/v1
kind: Website
metadata:
  name: verify-valid
  namespace: $NS
spec:
  replicas: 1
  url: https://example.com
EOF
then
  fail "Valid Website was rejected — check that the CRD validation allows replicas=1 and https URLs"
fi
echo "    Valid Website accepted"

# ── Check 3: replicas=15 is rejected ─────────────────────────────────────────
echo "[3/4] Testing that replicas=15 is rejected (maximum is 10)..."
if kubectl apply -f - >/dev/null 2>&1 <<EOF
apiVersion: dojo.io/v1
kind: Website
metadata:
  name: verify-bad-rep
  namespace: $NS
spec:
  replicas: 15
  url: https://example.com
EOF
then
  cleanup
  fail "replicas=15 was accepted — the CRD is missing the maximum: 10 validation rule"
fi
echo "    replicas=15 correctly rejected"

# ── Check 4: Missing url is rejected ─────────────────────────────────────────
echo "[4/4] Testing that a Website without url is rejected (url is required)..."
if kubectl apply -f - >/dev/null 2>&1 <<EOF
apiVersion: dojo.io/v1
kind: Website
metadata:
  name: verify-no-url
  namespace: $NS
spec:
  replicas: 1
EOF
then
  cleanup
  fail "Website without url was accepted — the CRD is missing the 'required: [url]' rule in spec"
fi
echo "    Missing url correctly rejected"

# ── Cleanup ───────────────────────────────────────────────────────────────────
cleanup

echo ""
echo "All checks passed. Submit this flag in the platform:"
echo ""
echo "    $FLAG"
