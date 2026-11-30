#!/usr/bin/env bash
# verify.sh — Challenge 07: function-go-templating conditional resource
set -uo pipefail

NS=dojo-crossplane
FLAG='KUBE{go_template_conditional_object_exists}'

fail() { echo "FAIL: $1" >&2; exit 1; }

# Check namespace
kubectl get namespace "$NS" >/dev/null 2>&1 \
  || fail "namespace '$NS' not found — run setup.sh first"

# Check claim exists and is Synced
kubectl -n "$NS" get dojoapps.platform.dojo.io debug-enabled-app >/dev/null 2>&1 \
  || fail "DojoApp claim 'debug-enabled-app' not found in '$NS' — apply the claim with spec.enableDebug=true"

CLAIM_SYNCED=$(kubectl -n "$NS" get dojoapps.platform.dojo.io debug-enabled-app \
  -o jsonpath='{.status.conditions[?(@.type=="Synced")].status}' 2>/dev/null)
[ "$CLAIM_SYNCED" = "True" ] \
  || fail "Claim 'debug-enabled-app' is not Synced (${CLAIM_SYNCED:-Unknown}) — check Composition template syntax"

# Check claim has enableDebug=true
ENABLE_DEBUG=$(kubectl -n "$NS" get dojoapps.platform.dojo.io debug-enabled-app \
  -o jsonpath='{.spec.enableDebug}' 2>/dev/null)
[ "$ENABLE_DEBUG" = "true" ] \
  || fail "Claim 'debug-enabled-app' must have spec.enableDebug=true (found: '${ENABLE_DEBUG:-unset}')"

# Check XR name from claim
XR_NAME=$(kubectl -n "$NS" get dojoapps.platform.dojo.io debug-enabled-app \
  -o jsonpath='{.spec.resourceRef.name}' 2>/dev/null)
[ -n "$XR_NAME" ] \
  || fail "Claim 'debug-enabled-app' has no resourceRef — not yet bound"

# Check the debug ConfigMap exists
EXPECTED_CM="debug-config-${XR_NAME}"
kubectl -n "$NS" get configmap "$EXPECTED_CM" >/dev/null 2>&1 \
  || fail "ConfigMap '$EXPECTED_CM' not found in '$NS' — the go-template must conditionally create it when enableDebug=true"

# Check ConfigMap has debug=true
DEBUG_VAL=$(kubectl -n "$NS" get configmap "$EXPECTED_CM" \
  -o jsonpath='{.data.debug}' 2>/dev/null)
[ "$DEBUG_VAL" = "true" ] \
  || fail "ConfigMap '$EXPECTED_CM' must have data.debug=true (found: '${DEBUG_VAL:-unset}')"

echo "OK Claim 'debug-enabled-app': Synced=True, enableDebug=true"
echo "OK XR name: $XR_NAME"
echo "OK ConfigMap '$EXPECTED_CM': data.debug=true"
echo ""
echo "All checks passed. Submit this flag in the platform:"
echo ""
echo "    $FLAG"
