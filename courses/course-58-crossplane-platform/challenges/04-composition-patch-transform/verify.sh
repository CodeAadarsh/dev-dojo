#!/usr/bin/env bash
# verify.sh — Challenge 04: Composition patch-and-transform label propagation
set -uo pipefail

NS=dojo-crossplane
FLAG='KUBE{label_patched_to_all_composed}'

fail() { echo "FAIL: $1" >&2; exit 1; }

# Check namespace
kubectl get namespace "$NS" >/dev/null 2>&1 \
  || fail "namespace '$NS' not found — run setup.sh first"

# Check claim exists and is Synced
kubectl -n "$NS" get dojoapps.platform.dojo.io labeled-app >/dev/null 2>&1 \
  || fail "DojoApp claim 'labeled-app' not found in '$NS' — apply the claim first"

CLAIM_SYNCED=$(kubectl -n "$NS" get dojoapps.platform.dojo.io labeled-app \
  -o jsonpath='{.status.conditions[?(@.type=="Synced")].status}' 2>/dev/null)
[ "$CLAIM_SYNCED" = "True" ] \
  || fail "DojoApp claim 'labeled-app' is not Synced (${CLAIM_SYNCED:-Unknown}) — check Composition is correct"

# Check primary ConfigMap exists
kubectl -n "$NS" get configmap labeled-app-primary >/dev/null 2>&1 \
  || fail "ConfigMap 'labeled-app-primary' not found in '$NS' — check the Composition creates this Object"

# Check primary ConfigMap has dojo/team=platform label
PRIMARY_LABEL=$(kubectl -n "$NS" get configmap labeled-app-primary \
  -o jsonpath='{.metadata.labels["dojo/team"]}' 2>/dev/null)
[ "$PRIMARY_LABEL" = "platform" ] \
  || fail "ConfigMap 'labeled-app-primary' must have label dojo/team=platform (found: '${PRIMARY_LABEL:-unset}')"

# Check secondary ConfigMap exists
kubectl -n "$NS" get configmap labeled-app-secondary >/dev/null 2>&1 \
  || fail "ConfigMap 'labeled-app-secondary' not found in '$NS' — check the Composition creates two Objects"

# Check secondary ConfigMap has dojo/team=platform label
SECONDARY_LABEL=$(kubectl -n "$NS" get configmap labeled-app-secondary \
  -o jsonpath='{.metadata.labels["dojo/team"]}' 2>/dev/null)
[ "$SECONDARY_LABEL" = "platform" ] \
  || fail "ConfigMap 'labeled-app-secondary' must have label dojo/team=platform (found: '${SECONDARY_LABEL:-unset}')"

echo "OK DojoApp claim 'labeled-app': Synced=True"
echo "OK ConfigMap 'labeled-app-primary': dojo/team=platform"
echo "OK ConfigMap 'labeled-app-secondary': dojo/team=platform"
echo ""
echo "All checks passed. Submit this flag in the platform:"
echo ""
echo "    $FLAG"
