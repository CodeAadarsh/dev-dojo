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
