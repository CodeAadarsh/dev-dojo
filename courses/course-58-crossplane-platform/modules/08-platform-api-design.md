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

## Debugging Platform API Design

Platform API issues are often lifecycle or migration problems — schema incompatibilities, stale XR revisions, or EnvironmentConfig misconfigurations.

| Symptom | Likely cause | Fix |
|---------|-------------|-----|
| New version of XRD not being used by existing XRs | Compositions still reference the old version; `referenceable` not updated | Update `referenceable: true` on the new version, `referenceable: false` on the old, and create a Composition targeting the new version |
| Breaking schema change breaks existing claims immediately | A required field was added without a default; existing XRs lack the field | Add a `default` to the new field or make it optional in the `required` list so existing XRs remain valid |
| Orphan + re-import fails to adopt existing resource | `crossplane.io/external-name` annotation doesn't match the exact external resource identifier | Use the cloud console or provider API to get the exact external identifier (e.g., ARN, resource ID) and set it precisely |
| EnvironmentConfig values not patched into Composition | `fromFieldPath` key name doesn't match what's in the EnvironmentConfig, or the EnvironmentConfig is for a different label selector | Run `kubectl get environmentconfig <name> -o yaml` to verify keys; check Composition's `environment.environmentConfigs` selector |
| Blue-green revision rollout causes resource churn | `compositionUpdatePolicy: Automatic` rolled the update to all XRs simultaneously | Set `compositionUpdatePolicy: Manual` before updating the Composition; use `spec.compositionRevisionRef` to test on individual XRs first |
| XRD annotation runbook not visible to developers | Annotations set on the XRD are not propagated to the Claim CRD | Developers must run `kubectl describe xrd <name>` directly — document this in the platform onboarding guide |
| Developer cannot find connection Secret | `writeConnectionSecretToRef` not set in the claim, and auto-generated name is not obvious | Instruct developers to always set `writeConnectionSecretToRef.name` in their claim; document the convention in the platform wiki |

### Diagnose each

```bash
# See all XRD versions and which is referenceable
kubectl get xrd <name> -o jsonpath='{.spec.versions[*].name}'
kubectl get xrd <name> -o jsonpath='{.spec.versions[*].referenceable}'

# Check which composition revision an XR is using
kubectl get xr <name> -o jsonpath='{.spec.compositionRevisionRef.name}'

# Roll back a single XR to a previous composition revision
kubectl patch xr <name> --type merge \
  -p '{"spec":{"compositionRevisionRef":{"name":"<previous-revision>"}}}'

# Verify EnvironmentConfig keys
kubectl get environmentconfig <name> -o yaml

# See platform XRD annotations
kubectl describe xrd <name> | grep -A 10 "Annotations"
```

## Checkpoint

You're ready for the next module when you can, without looking anything up:

1. Describe the IDP flywheel in one sentence — what is Crossplane's role, and what sustains the cycle?
2. Explain what a "golden path" is and name three characteristics of a well-designed one.
3. Describe the difference between breaking and non-breaking XRD schema changes — give one example of each.
4. Explain the six-step process for adding a new XRD version without breaking existing claims.
5. Describe the "orphan + re-import" migration pattern — when would you use it and what does `crossplane.io/external-name` do in that context?
6. Explain how `EnvironmentConfig` lets you inject cluster-level defaults without hardcoding them in every Composition.
7. Describe the four elements of a "platform contract" and where you encode them so developers can discover them.
8. Explain the "T-shirt sizes" pattern — how does it decouple developers from cloud-provider-specific details?
9. Describe `compositionUpdatePolicy: Manual` and how you use it to do a safe blue-green revision rollout.

➡ Next: Module 1 of the challenges — provision a namespaced app stack using Crossplane
