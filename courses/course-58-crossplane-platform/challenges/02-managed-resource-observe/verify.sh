#!/usr/bin/env bash
# verify.sh — Challenge 02: Object managed resource observing a ConfigMap
set -uo pipefail

NS=dojo-crossplane
FLAG='KUBE{object_resource_synced_and_ready}'

fail() { echo "FAIL: $1" >&2; exit 1; }

# Check namespace exists
kubectl get namespace "$NS" >/dev/null 2>&1 \
  || fail "namespace '$NS' not found — run setup.sh first"

# Check Object exists
kubectl get object dojo-app-config >/dev/null 2>&1 \
  || fail "Object 'dojo-app-config' not found — apply the Object manifest first"

# Check Object is Synced
SYNCED=$(kubectl get object dojo-app-config \
  -o jsonpath='{.status.conditions[?(@.type=="Synced")].status}' 2>/dev/null)
[ "$SYNCED" = "True" ] \
  || fail "Object 'dojo-app-config' is not Synced (Synced=${SYNCED:-Unknown}) — check provider-kubernetes logs"

# Check providerConfigRef is in-cluster
PROVIDER_REF=$(kubectl get object dojo-app-config \
  -o jsonpath='{.spec.providerConfigRef.name}' 2>/dev/null)
[ "$PROVIDER_REF" = "in-cluster" ] \
  || fail "Object must reference providerConfig 'in-cluster' (found: '${PROVIDER_REF:-unset}')"

# Check ConfigMap exists in dojo-crossplane
kubectl -n "$NS" get configmap dojo-app-config >/dev/null 2>&1 \
  || fail "ConfigMap 'dojo-app-config' not found in namespace '$NS' — the Object has not synced yet"

# Check ConfigMap has APP_ENV=production
APP_ENV=$(kubectl -n "$NS" get configmap dojo-app-config \
  -o jsonpath='{.data.APP_ENV}' 2>/dev/null)
[ "$APP_ENV" = "production" ] \
  || fail "ConfigMap 'dojo-app-config' must have data.APP_ENV=production (found: '${APP_ENV:-unset}')"

echo "OK Object 'dojo-app-config': Synced=True"
echo "OK ConfigMap 'dojo-app-config' in $NS: APP_ENV=production"
echo ""
echo "All checks passed. Submit this flag in the platform:"
echo ""
echo "    $FLAG"
