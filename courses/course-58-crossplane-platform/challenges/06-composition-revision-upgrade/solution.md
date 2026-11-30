# Solution — Challenge 06: Composition Revision Upgrade

## Step 1: Update the Composition to Create Revision 2

```bash
kubectl annotate composition xdojoapps-revtest dojo/version=v2 --overwrite
```

This creates a new `CompositionRevision` object. Crossplane creates a revision every time the Composition spec or annotations change.

## Step 2: Find the New Revision

```bash
kubectl get compositionrevision \
  -l crossplane.io/composition-name=xdojoapps-revtest \
  --sort-by=.metadata.creationTimestamp

# The last row is the newest revision
# Note the name: e.g., xdojoapps-revtest-b2c3d4e5f6
```

## Step 3: Find the XR Name

```bash
XR_NAME=$(kubectl -n dojo-crossplane get dojoapps.platform.dojo.io revision-test-app \
  -o jsonpath='{.spec.resourceRef.name}')
echo "XR name: $XR_NAME"
```

## Step 4: Get the Latest Revision Name

```bash
NEW_REV=$(kubectl get compositionrevision \
  -l crossplane.io/composition-name=xdojoapps-revtest \
  --sort-by=.metadata.creationTimestamp \
  -o jsonpath='{.items[-1].metadata.name}')
echo "New revision: $NEW_REV"
```

## Step 5: Patch the XR to Use the New Revision

```bash
kubectl patch xdojoapps.platform.dojo.io "$XR_NAME" --type merge \
  -p "{\"spec\":{\"compositionRevisionRef\":{\"name\":\"$NEW_REV\"}}}"
```

## Step 6: Verify

```bash
# Confirm the XR is on the new revision
kubectl get xdojoapps.platform.dojo.io "$XR_NAME" \
  -o jsonpath='{.spec.compositionRevisionRef.name}'

bash verify.sh
```

## Why This Matters

With `compositionUpdatePolicy: Manual`, XRs are pinned to the revision they were created on. This is production-safe: a Composition update does not automatically change all existing resources. You can:
- Test the new revision on one XR
- Roll back by pointing `compositionRevisionRef` back to the old revision
- Batch-migrate when confident

With `compositionUpdatePolicy: Automatic`, all XRs would immediately move to the latest revision — faster but riskier.
