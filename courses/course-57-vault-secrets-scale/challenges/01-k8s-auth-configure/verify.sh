#!/usr/bin/env bash
set -uo pipefail

NAMESPACE="dojo-vault"
fail() { echo "FAIL: $1" >&2; exit 1; }

echo "==> Verifying: Kubernetes Auth Method (challenge 01)"

kubectl get namespace "$NAMESPACE" >/dev/null 2>&1 \
  || fail "Namespace $NAMESPACE not found — run setup.sh first"

VAULT_POD=$(kubectl get pod -n "$NAMESPACE" -l app=vault \
  -o jsonpath='{.items[0].metadata.name}' 2>/dev/null)
[ -n "$VAULT_POD" ] || fail "Vault pod not found in $NAMESPACE"

VAULT_PHASE=$(kubectl get pod "$VAULT_POD" -n "$NAMESPACE" \
  -o jsonpath='{.status.phase}' 2>/dev/null)
[ "$VAULT_PHASE" = "Running" ] \
  || fail "Vault pod is not Running (phase=$VAULT_PHASE)"

echo "    Vault pod: $VAULT_POD ($VAULT_PHASE)"

# Check kubernetes auth method is enabled
AUTH_TYPE=$(kubectl exec -n "$NAMESPACE" "$VAULT_POD" -- \
  sh -c 'VAULT_ADDR=http://127.0.0.1:8200 VAULT_TOKEN=root vault auth list -format=table 2>/dev/null' \
  | grep -c "kubernetes/" || true)
[ "$AUTH_TYPE" -gt 0 ] \
  || fail "kubernetes auth method is not enabled — run: vault auth enable kubernetes"

echo "    [OK] kubernetes auth method is enabled"

# Check kubernetes/config has a kubernetes_host set
K8S_HOST=$(kubectl exec -n "$NAMESPACE" "$VAULT_POD" -- \
  sh -c 'VAULT_ADDR=http://127.0.0.1:8200 VAULT_TOKEN=root vault read -field=kubernetes_host auth/kubernetes/config 2>/dev/null' \
  || true)
[ -n "$K8S_HOST" ] \
  || fail "auth/kubernetes/config has no kubernetes_host — configure the auth method"

echo "    [OK] kubernetes_host: $K8S_HOST"

# Check the dojo-reader role exists
ROLE_SA=$(kubectl exec -n "$NAMESPACE" "$VAULT_POD" -- \
  sh -c 'VAULT_ADDR=http://127.0.0.1:8200 VAULT_TOKEN=root vault read -field=bound_service_account_names auth/kubernetes/role/dojo-reader 2>/dev/null' \
  || true)
[ -n "$ROLE_SA" ] \
  || fail "Role 'dojo-reader' not found in auth/kubernetes — create it bound to SA dojo-reader"

echo "    [OK] role dojo-reader bound_service_account_names: $ROLE_SA"

# Check the KV secret exists and contains the flag field
FLAG=$(kubectl exec -n "$NAMESPACE" "$VAULT_POD" -- \
  sh -c 'VAULT_ADDR=http://127.0.0.1:8200 VAULT_TOKEN=root vault kv get -field=flag secret/dojo/challenge-01 2>/dev/null' \
  || true)
[ -n "$FLAG" ] \
  || fail "secret/dojo/challenge-01 not found or missing 'flag' field — write the secret"

echo "    [OK] secret/dojo/challenge-01 flag field found"
echo ""
echo "$FLAG"
