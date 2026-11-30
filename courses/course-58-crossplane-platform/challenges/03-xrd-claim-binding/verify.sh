#!/usr/bin/env bash
# verify.sh — Challenge 03: XRD Claim Binding
set -uo pipefail

NS=dojo-crossplane
FLAG='KUBE{claim_bound_to_composite_resource}'

fail() { echo "FAIL: $1" >&2; exit 1; }

# Check XRD exists
kubectl get xrd xdojoapps.platform.dojo.io >/dev/null 2>&1 \
  || fail "XRD 'xdojoapps.platform.dojo.io' not found — apply the CompositeResourceDefinition first"

# Check XRD is Established
XRD_ESTABLISHED=$(kubectl get xrd xdojoapps.platform.dojo.io \
  -o jsonpath='{.status.conditions[?(@.type=="Established")].status}' 2>/dev/null)
[ "$XRD_ESTABLISHED" = "True" ] \
  || fail "XRD 'xdojoapps.platform.dojo.io' is not Established yet (Established=${XRD_ESTABLISHED:-Unknown})"

# Check Claim exists
kubectl -n "$NS" get dojoapps.platform.dojo.io my-app >/dev/null 2>&1 \
  || fail "DojoApp claim 'my-app' not found in namespace '$NS' — apply the claim first"

# Check Claim is Synced
CLAIM_SYNCED=$(kubectl -n "$NS" get dojoapps.platform.dojo.io my-app \
  -o jsonpath='{.status.conditions[?(@.type=="Synced")].status}' 2>/dev/null)
[ "$CLAIM_SYNCED" = "True" ] \
  || fail "DojoApp claim 'my-app' is not Synced (Synced=${CLAIM_SYNCED:-Unknown}) — check that a matching Composition exists"

# Check Claim has a resourceRef (is bound)
XR_NAME=$(kubectl -n "$NS" get dojoapps.platform.dojo.io my-app \
  -o jsonpath='{.spec.resourceRef.name}' 2>/dev/null)
[ -n "$XR_NAME" ] \
  || fail "DojoApp claim 'my-app' has no spec.resourceRef — the claim is not yet bound to a composite resource"

# Check the XR exists
kubectl get xdojoapps.platform.dojo.io "$XR_NAME" >/dev/null 2>&1 \
  || fail "Composite resource '$XR_NAME' not found at cluster scope — Crossplane should have created it automatically"

echo "OK XRD 'xdojoapps.platform.dojo.io': Established=True"
echo "OK DojoApp claim 'my-app': Synced=True"
echo "OK Claim bound to XR: $XR_NAME"
echo ""
echo "All checks passed. Submit this flag in the platform:"
echo ""
echo "    $FLAG"
