# Module 4 — Compositions

## What a Composition Does

A `Composition` is the implementation behind an XRD. It describes *how* to create the composed resources that satisfy a composite resource claim — what objects to create, how to map fields from the XR spec to those objects, and how to route connection details back up.

A single XRD can have multiple Compositions (e.g., one for AWS, one for GCP, one using provider-kubernetes for local dev). The claim or composite selects between them via `compositionRef` or `compositionSelector`.

## Composition Structure

```yaml
apiVersion: apiextensions.crossplane.io/v1
kind: Composition
metadata:
  name: xapps-kubernetes
spec:
  compositeTypeRef:
    apiVersion: platform.example.org/v1alpha1
    kind: XApp
  mode: Pipeline        # or Resources (legacy)
  pipeline:
    - step: patch-and-transform
      functionRef:
        name: function-patch-and-transform
      input:
        apiVersion: pt.fn.crossplane.io/v1beta1
        kind: Resources
        resources:
          - name: deployment
            base:
              apiVersion: kubernetes.crossplane.io/v1alpha2
              kind: Object
              ...
            patches:
              - ...
```

## Resources Mode (Legacy) vs Pipeline Mode

Crossplane supports two Composition modes:

**Resources mode** (deprecated, still supported):
```yaml
spec:
  resources:
    - name: my-resource
      base: ...
      patches: ...
```

**Pipeline mode** (current, recommended):
```yaml
spec:
  mode: Pipeline
  pipeline:
    - step: patch-and-transform
      functionRef:
        name: function-patch-and-transform
      input: ...
```

Pipeline mode enables chaining multiple functions, composing with go-templating, and writing custom functions. All new Compositions should use Pipeline mode.

## Patch and Transform

Patches move data between the composite resource (XR) and composed resources. The core patch types:

### FromCompositeFieldPath

Copy a field from the XR to a composed resource:
```yaml
patches:
  - type: FromCompositeFieldPath
    fromFieldPath: spec.replicas
    toFieldPath: spec.forProvider.manifest.spec.replicas
```

### ToCompositeFieldPath

Copy a field from a composed resource back up to the XR (useful for status):
```yaml
patches:
  - type: ToCompositeFieldPath
    fromFieldPath: status.atProvider.manifest.status.loadBalancer.ingress[0].ip
    toFieldPath: status.address
```

### CombineFromComposite

Combine multiple XR fields into one composed resource field:
```yaml
patches:
  - type: CombineFromComposite
    combine:
      variables:
        - fromFieldPath: metadata.name
        - fromFieldPath: spec.region
      strategy: string
      string:
        fmt: "%s-%s"
    toFieldPath: spec.forProvider.manifest.metadata.name
```

### Transforms

Transforms modify values during patching:

```yaml
patches:
  - type: FromCompositeFieldPath
    fromFieldPath: spec.size
    toFieldPath: spec.forProvider.manifest.spec.resources.requests.memory
    transforms:
      - type: map
        map:
          small: "256Mi"
          medium: "1Gi"
          large: "4Gi"
```

Available transform types: `map`, `math`, `string`, `convert`, `match`.

## Environment Configs

`EnvironmentConfig` provides cluster-level key-value data that any Composition can read:

```yaml
apiVersion: apiextensions.crossplane.io/v1alpha1
kind: EnvironmentConfig
metadata:
  name: cluster-defaults
data:
  clusterDomain: cluster.local
  registryPrefix: registry.internal.example.org
```

In a Composition, patch from the environment:
```yaml
patches:
  - type: FromEnvironmentFieldPath
    fromFieldPath: registryPrefix
    toFieldPath: spec.forProvider.manifest.spec.containers[0].image
    transforms:
      - type: string
        string:
          type: Format
          fmt: "%s/my-app:latest"
```

Environment patches are evaluated per-XR, with optional label selectors to pick different EnvironmentConfigs per claim.

## Composition Revisions

Every time a Composition is updated, Crossplane creates a new `CompositionRevision`. Existing XRs continue to use the revision they were created with unless:
- The Composition's `updatePolicy` is `Automatic` (all XRs are updated immediately)
- You manually update `spec.compositionRevisionRef` on individual XRs

```bash
# List all revisions
kubectl get compositionrevision

# See which revision an XR is using
kubectl get xapp my-app -o jsonpath='{.spec.compositionRevisionRef.name}'
```

Using `Manual` update policy gives you safe rollout control: test the new revision on a subset of XRs before rolling out to all.

## Readiness Checks

Composed resources can declare custom readiness checks instead of relying on the default `Ready` condition:

```yaml
resources:
  - name: deployment
    readinessChecks:
      - type: MatchString
        fieldPath: status.atProvider.manifest.status.availableReplicas
        matchString: "1"
      - type: NonEmpty
        fieldPath: status.atProvider.manifest.status.loadBalancer.ingress
```

This prevents the XR from reporting `Ready=True` until the external resource is actually serving traffic.
