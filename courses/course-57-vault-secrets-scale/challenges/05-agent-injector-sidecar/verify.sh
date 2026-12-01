#!/usr/bin/env bash
set -uo pipefail

NAMESPACE="dojo-vault"
fail() { echo "FAIL: $1" >&2; exit 1; }

echo "==> Verifying: Vault Agent Injector (challenge 05)"

kubectl get namespace "$NAMESPACE" >/dev/null 2>&1 \
  || fail "Namespace $NAMESPACE not found — run setup.sh first"

VAULT_POD=$(kubectl get pod -n "$NAMESPACE" -l app=vault \
  -o jsonpath='{.items[0].metadata.name}' 2>/dev/null)
[ -n "$VAULT_POD" ] || fail "Vault pod not found in $NAMESPACE"

echo "    Vault pod: $VAULT_POD"

# Find the injector-test pod
TEST_POD=$(kubectl get pod -n "$NAMESPACE" -l app=injector-test \
  -o jsonpath='{.items[0].metadata.name}' 2>/dev/null || true)
[ -n "$TEST_POD" ] \
  || fail "No pod with label app=injector-test found in $NAMESPACE — deploy your annotated pod"

TEST_PHASE=$(kubectl get pod "$TEST_POD" -n "$NAMESPACE" \
  -o jsonpath='{.status.phase}' 2>/dev/null)
[ "$TEST_PHASE" = "Running" ] \
  || fail "Pod $TEST_POD is not Running (phase=$TEST_PHASE) — check: kubectl describe pod $TEST_POD -n $NAMESPACE"

echo "    Test pod: $TEST_POD ($TEST_PHASE)"

# Check /vault/secrets/app-config exists in the pod
FILE_EXISTS=$(kubectl exec -n "$NAMESPACE" "$TEST_POD" -- \
  sh -c 'test -f /vault/secrets/app-config && echo yes || echo no' 2>/dev/null \
  || echo "no")
[ "$FILE_EXISTS" = "yes" ] \
  || fail "/vault/secrets/app-config not found in pod $TEST_POD — check injector annotations and logs"

echo "    [OK] /vault/secrets/app-config exists in pod"

# Check the file contains api_key=supersecret42
API_KEY=$(kubectl exec -n "$NAMESPACE" "$TEST_POD" -- \
  sh -c 'grep "^api_key=" /vault/secrets/app-config 2>/dev/null | cut -d= -f2' \
  || true)
[ "$API_KEY" = "supersecret42" ] \
  || fail "/vault/secrets/app-config does not contain api_key=supersecret42 (got: '$API_KEY') — check template annotation"

echo "    [OK] app-config contains api_key=supersecret42"

FLAG=$(kubectl exec -n "$NAMESPACE" "$VAULT_POD" -- \
  sh -c 'VAULT_ADDR=http://127.0.0.1:8200 VAULT_TOKEN=root vault kv get -field=flag secret/dojo/challenge-05 2>/dev/null' \
  || true)
[ -n "$FLAG" ] || fail "Flag secret not found — run setup.sh"

echo ""
echo "$FLAG"
