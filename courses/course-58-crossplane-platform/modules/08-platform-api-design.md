# Module 8 — Platform API Design

## The Internal Developer Platform Flywheel

A successful IDP is not built in a week — it compounds. The flywheel:

```
Platform team ships golden path
        │
        ▼
Developers use it, give feedback
        │
        ▼
Platform team improves XRD schema + Composition
        │
        ▼
Lower cognitive load → more adoption
        │
        ▼
More feedback → better abstractions
        │
        ▼ (repeat)
```

Crossplane is the technical backbone of this flywheel. XRDs are the contracts; Compositions are the implementations; claims are the developer touchpoints.

## Golden Paths

A golden path is an opinionated, pre-approved route to deploying a standard workload. It trades flexibility for speed, safety, and compliance.

Characteristics of a good golden path:
- Developer can deploy in < 5 minutes with zero cloud-provider knowledge
- Schema accepts 3–7 fields; everything else has a sensible default
- Validation rejects unsafe inputs at admission time
- Connection details are automatically available as a Secret in the developer's namespace
- Upgrading the platform (new Composition revision) is transparent to developers

```yaml
# Developer experience: simple, abstract, namespaced
apiVersion: platform.example.org/v1alpha1
kind: Database
metadata:
  name: orders-db
  namespace: team-payments
spec:
  engine: postgres
  size: medium
  backupsEnabled: true
# No mention of RDS, instance classes, VPCs, IAM roles, parameter groups.
# Platform abstracts all of that.
```

## XRD Versioning

XRDs support multiple versions using the same semantics as Kubernetes CRD versioning:

```yaml
spec:
  versions:
    - name: v1alpha1
      served: true
      referenceable: false    # old version: Compositions no longer reference it
      schema:
        openAPIV3Schema: ...
    - name: v1beta1
      served: true
      referenceable: true     # new version: Compositions target this
      schema:
        openAPIV3Schema: ...
```

### Adding a New Version

1. Add the new version to the XRD with `served: true, referenceable: false`
2. Create a new Composition that targets the new version
3. Test the new Composition on a subset of XRs by setting `spec.compositionRevisionRef` manually
4. Set the new version as `referenceable: true`, set old version to `referenceable: false`
5. Migrate existing XRs: update their `spec.compositionRevisionRef` or use the `Automatic` update policy
6. After migration is complete, set the old version `served: false` and eventually remove it

### Breaking vs Non-Breaking Changes

**Non-breaking** (safe to roll out without migration):
- Adding optional fields with defaults
- Widening enum values
- Adding new connection detail keys

**Breaking** (requires migration):
- Renaming or removing fields
- Changing field types
- Narrowing enum values
- Changing the claim kind name

## Schema Design Patterns

### T-shirt Sizes

Map developer intuition to provider specifics using enums and transforms:
```yaml
size:
  type: string
  enum: [nano, micro, small, medium, large, xlarge]
  default: small
```

Transforms in the Composition map `small → db.t3.small`, `medium → db.t3.medium`, etc. When the cloud provider changes instance families, the platform team updates the Composition — developers don't see the change.

### Namespace Propagation

Always propagate the claim's namespace to composed resources so resources land in the right place:
```yaml
patches:
  - type: FromCompositeFieldPath
    fromFieldPath: spec.claimRef.namespace
    toFieldPath: spec.forProvider.manifest.metadata.namespace
```

### Environment-Specific Defaults

Use EnvironmentConfig to inject cluster-level defaults (registry, storage class, region) without hardcoding them in Compositions:
```yaml
patches:
  - type: FromEnvironmentFieldPath
    fromFieldPath: defaultStorageClass
    toFieldPath: spec.forProvider.manifest.spec.storageClassName
    policy:
      fromFieldPath: Optional    # don't fail if not set
```

## Migration Patterns

### Blue-Green Composition Revisions

For zero-downtime Composition updates:
1. Create new Composition revision (Crossplane does this automatically on update)
2. Set `compositionUpdatePolicy: Manual` on the XRD
3. For each XR, test with new revision: `kubectl patch xapp my-app --type merge -p '{"spec":{"compositionRevisionRef":{"name":"xapps-v2"}}}'`
4. Roll back individual XRs if needed: update `compositionRevisionRef` to the previous revision
5. When satisfied, batch-update all XRs to the new revision

### Orphan + Re-Import

For migrating an XRD's group or kind:
1. Set `deletionPolicy: Orphan` on all existing MRs
2. Delete the old XRD (and its XRs/claims) — MRs are orphaned, external resources survive
3. Create the new XRD
4. Create new MRs with `crossplane.io/external-name` matching existing external resources
5. Crossplane adopts the existing resources without recreating them

## The Platform Contract

A well-designed platform XRD enforces a contract:
- **Input**: what the developer declares (abstract fields)
- **Output**: what the platform delivers (connection Secret, status conditions)
- **SLA**: how long until `Ready=True` (documented in the XRD description)
- **Escape hatch**: how to get platform team help (Slack channel, runbook link in XRD annotation)

```yaml
metadata:
  name: xdatabases.platform.example.org
  annotations:
    platform.example.org/runbook: "https://wiki.example.org/db-platform"
    platform.example.org/slack: "#platform-database"
    platform.example.org/sla: "Ready within 3 minutes on first provision"
```

Encode the contract in annotations so `kubectl describe` surfaces it to developers who look at the XRD directly.
