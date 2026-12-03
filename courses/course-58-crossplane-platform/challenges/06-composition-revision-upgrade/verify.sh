#!/usr/bin/env bash
# verify.sh — Challenge 06: Composition revision upgrade
set -uo pipefail

NS=dojo-crossplane
FLAG='KUBE{composition_revision_two_applied}'

fail() { echo "FAIL: $1" >&2; exit 1; }

# Check XRD is Established
kubectl get xrd xdojoapps.platform.dojo.io >/dev/null 2>&1 \
  || fail "XRD 'xdojoapps.platform.dojo.io' not found — run setup.sh"

XRD_ESTABLISHED=$(kubectl get xrd xdojoapps.platform.dojo.io \
  -o jsonpath='{.status.conditions[?(@.type=="Established")].status}' 2>/dev/null)
[ "$XRD_ESTABLISHED" = "True" ] \
  || fail "XRD not Established (${XRD_ESTABLISHED:-Unknown})"

# Check claim exists and is Synced
kubectl -n "$NS" get dojoapps.platform.dojo.io revision-test-app >/dev/null 2>&1 \
  || fail "DojoApp claim 'revision-test-app' not found in '$NS' — run setup.sh"

CLAIM_SYNCED=$(kubectl -n "$NS" get dojoapps.platform.dojo.io revision-test-app \
  -o jsonpath='{.status.conditions[?(@.type=="Synced")].status}' 2>/dev/null)
[ "$CLAIM_SYNCED" = "True" ] \
  || fail "Claim 'revision-test-app' is not Synced (${CLAIM_SYNCED:-Unknown})"

# Find the XR
XR_NAME=$(kubectl -n "$NS" get dojoapps.platform.dojo.io revision-test-app \
  -o jsonpath='{.spec.resourceRef.name}' 2>/dev/null)
[ -n "$XR_NAME" ] \
  || fail "Claim 'revision-test-app' has no resourceRef — claim is not bound yet"

# Check which revision the XR is using
CURRENT_REV=$(kubectl get xdojoapps.platform.dojo.io "$XR_NAME" \
  -o jsonpath='{.spec.compositionRevisionRef.name}' 2>/dev/null)
[ -n "$CURRENT_REV" ] \
  || fail "XR '$XR_NAME' has no compositionRevisionRef — patch it to point to the new revision"

# Check the CompositionRevision exists
kubectl get compositionrevision "$CURRENT_REV" >/dev/null 2>&1 \
  || fail "CompositionRevision '$CURRENT_REV' not found"

# Check revision number is >= 2
REV_NUM=$(kubectl get compositionrevision "$CURRENT_REV" \
  -o jsonpath='{.spec.revision}' 2>/dev/null)
[ -n "$REV_NUM" ] || fail "CompositionRevision '$CURRENT_REV' has no spec.revision field"
[ "$REV_NUM" -ge 2 ] 2>/dev/null \
  || fail "XR must reference a revision with spec.revision >= 2 (current revision: ${REV_NUM:-unknown})"

# Check the revision has the dojo/version=v2 annotation
DOJO_VERSION=$(kubectl get compositionrevision "$CURRENT_REV" \
  -o jsonpath='{.metadata.annotations["dojo/version"]}' 2>/dev/null)
[ "$DOJO_VERSION" = "v2" ] \
  || fail "CompositionRevision '$CURRENT_REV' must have annotation dojo/version=v2 (found: '${DOJO_VERSION:-unset}'). Update the Composition with: kubectl annotate composition xdojoapps-revtest dojo/version=v2 --overwrite"

echo "OK Claim 'revision-test-app': Synced=True, bound to XR=$XR_NAME"
echo "OK XR uses CompositionRevision: $CURRENT_REV (revision=$REV_NUM)"
echo "OK CompositionRevision annotation: dojo/version=v2"
echo ""
echo "All checks passed. Submit this flag in the platform:"
echo ""
echo "    $FLAG"
