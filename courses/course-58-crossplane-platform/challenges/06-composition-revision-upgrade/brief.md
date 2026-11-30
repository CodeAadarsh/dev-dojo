# Challenge 06 — Composition Revision Upgrade: Safe Rollout

## Context

`setup.sh` creates a DojoApp XRD (or reuses the one from challenge-03), a Composition at revision 1, and submits a claim `revision-test-app` using `compositionUpdatePolicy: Manual`. Because the update policy is Manual, the XR will not automatically adopt new Composition revisions.

## Objectives

1. Update the Composition `xdojoapps-revtest` to add an annotation `dojo/version: v2` — this creates revision 2.
2. Find the name of the new `CompositionRevision` object for revision 2.
3. Patch the XR `revision-test-app-*` to point `spec.compositionRevisionRef.name` to the new revision.
4. Confirm the XR is using the new revision.
5. Run `verify.sh`.

## Finding the Current State

```bash
# See all composition revisions
kubectl get compositionrevision

# Find which revision the XR is on
kubectl get xdojoapps.platform.dojo.io -o \
  jsonpath='{range .items[*]}{.metadata.name}{"\t"}{.spec.compositionRevisionRef.name}{"\n"}{end}'
```

## Updating the Composition

```bash
kubectl annotate composition xdojoapps-revtest dojo/version=v2 --overwrite
```

This triggers a Composition update which creates a new `CompositionRevision`. List revisions to find the new one:
```bash
kubectl get compositionrevision -l crossplane.io/composition-name=xdojoapps-revtest
```

## Upgrading the XR

Once you have the new revision name (e.g., `xdojoapps-revtest-b2c3d4e5`):
```bash
XR_NAME=$(kubectl get xdojoapps.platform.dojo.io \
  -o jsonpath='{.items[0].metadata.name}')
NEW_REV=$(kubectl get compositionrevision \
  -l crossplane.io/composition-name=xdojoapps-revtest \
  --sort-by=.metadata.creationTimestamp \
  -o jsonpath='{.items[-1].metadata.name}')

kubectl patch xdojoapps.platform.dojo.io "$XR_NAME" --type merge \
  -p "{\"spec\":{\"compositionRevisionRef\":{\"name\":\"$NEW_REV\"}}}"
```

## What verify.sh checks

1. XRD `xdojoapps.platform.dojo.io` is Established.
2. Claim `revision-test-app` exists in `dojo-crossplane` and is Synced.
3. The XR's `spec.compositionRevisionRef.name` matches a CompositionRevision with `revision >= 2`.
4. That CompositionRevision has the annotation `dojo/version: v2`.
