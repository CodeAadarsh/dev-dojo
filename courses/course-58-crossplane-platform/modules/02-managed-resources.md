# Module 2 — Managed Resources

## What a Managed Resource Is

A **Managed Resource (MR)** is a cluster-scoped Kubernetes object that represents one external resource — a cloud bucket, a database instance, a Kubernetes object in another cluster, or a Helm release. Each provider defines its own MR kinds via CRDs.

The provider controller continuously reconciles the MR's `spec.forProvider` against the external system state reported in `status.atProvider`.

## ProviderConfig

Before a provider can manage resources, it must know *how* to authenticate with the external system. The `ProviderConfig` object holds that configuration:

```yaml
apiVersion: kubernetes.crossplane.io/v1alpha1
kind: ProviderConfig
metadata:
  name: in-cluster
spec:
  credentials:
    source: InjectedIdentity   # use the provider pod's ServiceAccount
```

For cloud providers (AWS, GCP, Azure) the `ProviderConfig` references a Secret containing credentials. For `provider-kubernetes` the `InjectedIdentity` source uses the pod's own RBAC to reach the Kubernetes API — no Secret needed if the provider's ServiceAccount has the right ClusterRole.

Every Managed Resource references its ProviderConfig via:
```yaml
spec:
  providerConfigRef:
    name: in-cluster
```

If `providerConfigRef` is omitted, the provider looks for a ProviderConfig named `default`.

## Managed Resource Lifecycle

The provider controller runs a continuous observe-compare-act loop:

```
Observe external resource
        │
        ▼
Does it exist?
  No  ──► Create external resource, set status.atProvider
  Yes ──► Diff spec.forProvider vs actual state
              │
              ▼
          Drift? ──► Update external resource
              │
          No drift ──► Mark Synced=True, check health ──► Mark Ready=True
```

### Create

When an MR is first applied, the provider calls the external API to create the resource. The provider stores the external resource's identifier in `status.atProvider` and sets `status.conditions[Synced]=True` once the create call succeeds.

### Observe

On every reconciliation interval (default 1 minute for most providers), the provider re-reads the external resource and refreshes `status.atProvider`. If the external resource has drifted from `spec.forProvider`, the provider re-applies the desired state.

### Update

Changes to `spec.forProvider` trigger an update call to the external API. Not all fields are updatable (e.g., RDS instance class changes require replace). Immutable fields are documented per-provider.

### Delete

When an MR is deleted from Kubernetes, the provider deletes the external resource by default. This is controlled by the `deletionPolicy` field.

## The `external-name` Annotation

The `crossplane.io/external-name` annotation lets you control the name of the external resource:

```yaml
metadata:
  annotations:
    crossplane.io/external-name: my-bucket-prod-2024
```

Without this annotation, the provider generates a name from the MR name + a random suffix. With it, you can:
- **Adopt existing resources**: set `external-name` to match a resource that already exists; the provider will observe and manage it without recreating it.
- **Deterministic names**: enforce consistent naming in production environments.

## Deletion Policy

The `spec.deletionPolicy` field controls what happens to the external resource when the MR is deleted:

| Policy | Behavior |
|--------|----------|
| `Delete` (default) | External resource is deleted |
| `Orphan` | External resource is left in place; MR is removed from Kubernetes |

`Orphan` is useful for migrating resources between Crossplane installations or for protecting stateful resources like databases from accidental deletion.

```yaml
spec:
  deletionPolicy: Orphan
  forProvider:
    region: us-east-1
```

## Management Policies

Newer versions of Crossplane (v1.14+) introduced `managementPolicies` as a replacement for `deletionPolicy`, offering finer-grained control:

```yaml
spec:
  managementPolicies:
    - Observe    # only observe; never create/update/delete
    # - Create
    # - Update
    # - Delete
    # - LateInitialize
```

The `Observe` policy is powerful for importing existing resources into Crossplane management without taking over ownership immediately.

## Watching MR Status

```bash
# Watch a managed resource until it is Ready
kubectl get object my-configmap -w

# See the full status including conditions
kubectl describe object my-configmap

# Check all managed resources across all types
kubectl get managed
```

The `kubectl get managed` command uses the `managed` category, which all Crossplane MR CRDs belong to by default.

## Common Failure Modes

| Symptom | Likely Cause |
|---------|-------------|
| `Synced=False`, message contains "credentials" | ProviderConfig missing or references a non-existent Secret |
| `Synced=False`, message contains "already exists" | External resource exists but `external-name` doesn't match |
| `Ready=False` indefinitely after `Synced=True` | External resource is still provisioning; wait for health check |
| Provider pod in `CrashLoopBackOff` | Provider image pull failure or missing RBAC for its ServiceAccount |
