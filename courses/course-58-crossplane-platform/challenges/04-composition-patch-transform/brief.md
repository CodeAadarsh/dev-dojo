# Challenge 04 — Patch Labels From Claim to All Composed Resources

## Context

`setup.sh` prepares the environment and creates a DojoApp XRD (reusing the one from challenge-03 or creating it fresh). Your task is to write a Composition that propagates labels from the claim onto the metadata of every composed Object's inner manifest.

## Objectives

1. Create (or update) a Composition for `XDojoApp` (from challenge-03's XRD) that creates **two** `Object` resources.
2. Each Object's inner ConfigMap manifest must have a label `dojo/team` whose value comes from the claim's `spec.team` field.
3. Add `spec.team` (string) to the XRD schema (or submit a claim that provides it).
4. Submit a `DojoApp` claim named `labeled-app` in `dojo-crossplane` with `spec.team: platform`.
5. Run `verify.sh` to confirm both ConfigMaps have the propagated label.

## XRD Update: Add `spec.team`

The XRD from challenge-03 needs `spec.team` added. If that XRD exists, patch it; otherwise create it fresh with both fields.

The schema addition:
```yaml
team:
  type: string
  default: default
```

## Composition Patch Pattern

For each composed resource, add a patch:
```yaml
patches:
  - type: FromCompositeFieldPath
    fromFieldPath: spec.team
    toFieldPath: spec.forProvider.manifest.metadata.labels[dojo/team]
```

This copies `spec.team` from the XR (which mirrors the claim) into the label on the managed ConfigMap manifest.

## Claim to Submit

```yaml
apiVersion: platform.dojo.io/v1alpha1
kind: DojoApp
metadata:
  name: labeled-app
  namespace: dojo-crossplane
spec:
  appName: labeled-app
  team: platform
```

## What verify.sh checks

1. DojoApp claim `labeled-app` in `dojo-crossplane` is Synced.
2. ConfigMap `labeled-app-primary` exists in `dojo-crossplane` with label `dojo/team=platform`.
3. ConfigMap `labeled-app-secondary` exists in `dojo-crossplane` with label `dojo/team=platform`.
