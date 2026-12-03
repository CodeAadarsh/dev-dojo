# Module 3 — Composite Resources & XRDs

## CompositeResourceDefinition Deep Dive

A `CompositeResourceDefinition` (XRD) is the schema contract between platform engineers and developers. It defines:
1. The API group, kind, and versions for the composite resource
2. An optional claim kind (namespaced entry point for developers)
3. The OpenAPI schema for user-facing fields
4. Which connection detail keys are surfaced to claim consumers

### Minimal XRD

```yaml
apiVersion: apiextensions.crossplane.io/v1
kind: CompositeResourceDefinition
metadata:
  name: xapps.platform.example.org         # must be <plural>.<group>
spec:
  group: platform.example.org
  names:
    kind: XApp
    plural: xapps
  claimNames:
    kind: App
    plural: apps
  versions:
    - name: v1alpha1
      served: true
      referenceable: true                   # Compositions must reference this version
      schema:
        openAPIV3Schema:
          type: object
          properties:
            spec:
              type: object
              properties:
                replicas:
                  type: integer
                  default: 1
                image:
                  type: string
              required:
                - image
```

### The `referenceable` Flag

Only one version per XRD can be `referenceable: true` at a time. Compositions target the referenceable version. When you add a new version and want Compositions to use it, you update `referenceable` and handle migration (see Module 8).

### Claim Namespacing

When `claimNames` is defined, Crossplane creates two CRDs:
- `xapps.platform.example.org` — cluster-scoped composite resource
- `apps.platform.example.org` — namespaced claim

The claim is the developer-facing API. The composite resource is the platform-team-facing reconciliation object.

Developers in `team-a` apply:
```yaml
apiVersion: platform.example.org/v1alpha1
kind: App
metadata:
  name: frontend
  namespace: team-a
spec:
  replicas: 2
  image: nginx:1.27-alpine
```

Crossplane creates the XR `team-a-frontend-<hash>` at cluster scope and sets `status.claimRef` on the XR and `status.resourceRef` on the claim.

## Connection Details

Connection details are the bridge between composed resources and claim consumers. They allow a Composition to extract information from composed resources (e.g., a database endpoint or a generated password) and surface it as a Kubernetes Secret in the claim's namespace.

### XRD Connection Keys Declaration

The XRD declares which keys will be available:
```yaml
spec:
  connectionSecretKeys:
    - endpoint
    - port
    - username
    - password
```

### Claim Secret Reference

Developers can request the connection secret be written to a named Secret:
```yaml
spec:
  writeConnectionSecretToRef:
    name: my-app-conn
```

If omitted, Crossplane still writes the Secret (with an auto-generated name) if the XR produces connection details.

## Ready Conditions

An XR is `Ready=True` only when **all** composed resources have `Ready=True`. This is the aggregate health signal.

The propagation chain:
```
Managed Resource Ready=True
        │  (provider observes external resource is healthy)
        ▼
Composite Resource Ready=True
        │  (all composed MRs are Ready)
        ▼
Claim Ready=True
        │  (XR is Ready and bound)
        ▼
Developer sees: kubectl get app frontend -n team-a → READY=True
```

## Checking XRD Status

```bash
# See all XRDs and whether they are established
kubectl get xrd

# XRD is ready when ESTABLISHED=True and OFFERED=True
# ESTABLISHED: the XRD's CRDs have been registered in the API server
# OFFERED: the claim CRD has been registered (only if claimNames is set)

# Full details
kubectl describe xrd xapps.platform.example.org
```

An XRD in `Terminating` state means a composite resource still references it. You must delete all composites before the XRD can be removed.

## Schema Validation

XRDs support full OpenAPI v3 validation. Best practices:

```yaml
schema:
  openAPIV3Schema:
    type: object
    properties:
      spec:
        type: object
        required: [size]
        properties:
          size:
            type: string
            enum: [small, medium, large]
            description: "T-shirt size for the resource"
          region:
            type: string
            default: us-east-1
            pattern: '^[a-z]+-[a-z]+-[0-9]$'
```

Use enums to enforce golden path options. Use defaults so developers can omit optional fields. Avoid exposing provider-specific details in the claim schema — that is the platform abstraction boundary.

## Claim Binding States

| Claim status.bindingPhase | Meaning |
|--------------------------|---------|
| `Unbound` | Claim created, XR not yet created |
| `Bound` | XR created and claim references it |

A claim stays `Unbound` if no matching Composition exists. Check `kubectl describe` on the claim for the event that explains why.

## Debugging Composite Resources & XRDs

XRD and claim issues are often schema or status propagation problems — read the conditions carefully before guessing.

| Symptom | Likely cause | Fix |
|---------|-------------|-----|
| `kubectl get xrd` shows `ESTABLISHED=False` | Schema error in the XRD's `openAPIV3Schema`, or the XRD name doesn't follow `<plural>.<group>` convention | Run `kubectl describe xrd <name>` and read the `Established` condition message for the validation error |
| XRD stuck in `Terminating` | At least one XR still exists that was created from this XRD | Delete all XRs (and their claims) first: `kubectl get <xr-kind> -A`, then delete the XRD |
| Claim stays in `Unbound` phase | No `Composition` with a matching `compositeTypeRef` exists, or the XRD has no `claimNames` | Check `kubectl describe <claim>` for events; ensure a Composition exists that targets the XRD's group/kind/version |
| Connection Secret not appearing in claim namespace | XRD `connectionSecretKeys` not declared, or the Composition doesn't route connection details | Verify the XRD has `spec.connectionSecretKeys` and the Composition has `connectionDetails` on each relevant composed resource |
| XR is `Synced=True` but `Ready=False` | At least one composed resource is not `Ready` | Check `kubectl describe xr <name>` to see which composed resource is not ready, then investigate that MR |
| Schema validation rejects a valid-seeming claim | An `enum` or `pattern` constraint in the XRD is stricter than expected | Run the claim through `kubectl apply --dry-run=server -f <file>` to get the exact validation error |
| Old version of XR schema still active | `referenceable: true` was not updated to point at the new version | Update the XRD: set old version to `referenceable: false`, new version to `referenceable: true`; create a matching Composition |

### Diagnose each

```bash
# Check XRD establishment and offered status
kubectl get xrd -o wide

# See which XRs exist for a given XRD kind
kubectl get <xr-kind> -A

# Check claim binding status
kubectl get <claim-kind> -n <namespace>
kubectl describe <claim-kind> <name> -n <namespace>

# Trace which Composition an XR is using
kubectl get xr <name> -o jsonpath='{.spec.compositionRef.name}'

# Verify connection secret was written
kubectl get secret -n <claim-namespace>
```

## Checkpoint

You're ready for the next module when you can, without looking anything up:

1. Explain what an XRD defines and how it is analogous to a CRD — what are the two CRDs Crossplane creates from one XRD with `claimNames`?
2. Describe the purpose of the `referenceable` flag on an XRD version and what happens if it is changed.
3. Explain the two claim binding phases (`Unbound` and `Bound`) and what causes each.
4. Describe how connection details flow from a Managed Resource up to the claim namespace — name each hop.
5. Explain the ready condition propagation chain: MR → XR → XRC, and what must be true at each layer.
6. State why `claimNames` is optional and what changes in developer experience when it is omitted.
7. Describe how `enum` values and `default` values in the XRD schema help enforce a golden path.
8. Explain what happens when you delete an XRD that still has active composite resources.

➡ Next: Module 4 — Compositions
