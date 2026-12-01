#!/usr/bin/env bash
set -uo pipefail

NAMESPACE="dojo-backstage"

fail() { echo "FAIL: $1" >&2; exit 1; }

echo "==> Verifying: Permission Policy — Restrict Catalog Delete"

# 1. Namespace must exist
kubectl get namespace "$NAMESPACE" > /dev/null 2>&1 || fail "Namespace '$NAMESPACE' not found — run setup.sh first"

# 2. Backstage deployment must exist
kubectl get deployment backstage -n "$NAMESPACE" > /dev/null 2>&1 || fail "Backstage deployment not found in $NAMESPACE — run setup.sh first"

# 3. ConfigMap dojo-permission-policy must exist
kubectl get configmap dojo-permission-policy -n "$NAMESPACE" > /dev/null 2>&1 || \
  fail "ConfigMap 'dojo-permission-policy' not found in $NAMESPACE — create it first"

# 4. ConfigMap must have the policy-registration.txt key with correct value
CM_VALUE=$(kubectl get configmap dojo-permission-policy -n "$NAMESPACE" \
  -o jsonpath='{.data.policy-registration\.txt}' 2>/dev/null || true)
[ "$CM_VALUE" = "ownership-policy-registered" ] || \
  fail "ConfigMap key 'policy-registration.txt' must have value 'ownership-policy-registered', got: '$CM_VALUE'"

# 5. ConfigMap must have the dojo.backstage.io/policy=ownership label
CM_LABEL=$(kubectl get configmap dojo-permission-policy -n "$NAMESPACE" \
  -o jsonpath='{.metadata.labels.dojo\.backstage\.io/policy}' 2>/dev/null || true)
[ "$CM_LABEL" = "ownership" ] || \
  fail "ConfigMap must have label 'dojo.backstage.io/policy=ownership', got: '$CM_LABEL'"

# 6. Backstage deployment must have BACKSTAGE_PERMISSION_POLICY env var
ENV_VALUE=$(kubectl get deployment backstage -n "$NAMESPACE" \
  -o jsonpath='{.spec.template.spec.containers[0].env[?(@.name=="BACKSTAGE_PERMISSION_POLICY")].value}' 2>/dev/null || true)
[ "$ENV_VALUE" = "ownership" ] || \
  fail "Backstage deployment container must have env var BACKSTAGE_PERMISSION_POLICY=ownership, got: '$ENV_VALUE'"

echo ""
echo "==> All checks passed. Permission policy is registered in the cluster."
echo ""
echo 'KUBE{permission_policy_restricts_catalog_delete}'
