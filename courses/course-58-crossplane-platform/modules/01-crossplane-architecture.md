# Module 1 — Crossplane Architecture

## What Crossplane Is

Crossplane is a CNCF project that extends Kubernetes into a universal control plane. Instead of running workloads, it manages external infrastructure by modeling it as Kubernetes objects. The core idea: every cloud resource becomes a custom resource, every cloud API becomes a controller, and every infrastructure abstraction becomes a Composition.

The result is that platform teams can use `kubectl apply` to provision a database, a VPC, or an S3 bucket — and developers interact with simplified, namespaced "claim" objects rather than raw provider resources.

## The Four Layers

```
Developer         ──► XRC (Composite Resource Claim)         [namespaced]
                        │
Platform API      ──► XR  (Composite Resource)               [cluster-scoped]
                        │  (created by XRD + Composition)
Provider Layer    ──► Managed Resources                       [cluster-scoped]
                        │  (ProviderConfig + Provider)
External Systems  ──► Cloud APIs / Kubernetes / Helm
```

### Core Controller

The Crossplane core controller (`crossplane/crossplane`) runs in the `crossplane-system` namespace. It is responsible for:
- Installing and reconciling **Packages** (Providers, Configurations, Functions)
- Managing the Package revision lifecycle
- Providing the base CRDs for `CompositeResourceDefinition`, `Composition`, `EnvironmentConfig`, and the function pipeline

### Provider Controllers

Each Provider is a pod that runs its own controller-manager. When you install `provider-kubernetes`, Crossplane deploys a Deployment for it. The provider's controllers watch **Managed Resource** objects (e.g., `Object` for provider-kubernetes) and reconcile them against the external system.

Providers declare which Managed Resource types they own via their CRDs. Installing a Provider registers those CRDs in the cluster.

### Package Manager

The Package Manager handles installation, upgrades, and dependency resolution for three package types:

| Type | CRD | Purpose |
|------|-----|---------|
| `Provider` | `providers.pkg.crossplane.io` | Installs a provider pod + its MR CRDs |
| `Configuration` | `configurations.pkg.crossplane.io` | Bundles XRDs + Compositions as OCI images |
| `Function` | `functions.pkg.crossplane.io` | Installs a composition function pod |

Packages reference OCI images. The Package Manager pulls them, creates `ProviderRevision`/`ConfigurationRevision`/`FunctionRevision` objects, and health-gates activation.

### XRD / XR / XRC — The Abstraction Stack

**CompositeResourceDefinition (XRD)** is the schema definition. It is analogous to a CRD for your platform API. The XRD declares:
- The composite resource group, kind, and version (e.g., `xdatabases.platform.example.org/v1alpha1`)
- An optional claim kind (namespaced resource developers interact with)
- The OpenAPI schema for user-facing fields
- Which connection detail keys the XR exposes

**Composite Resource (XR)** is the cluster-scoped object created when a claim is submitted (or directly by an operator). It is owned by the Composition and drives the reconciliation that creates Managed Resources.

**Composite Resource Claim (XRC)** is the namespaced, developer-facing object. When a developer applies an XRC, the Crossplane core controller creates the corresponding cluster-scoped XR and binds them together via `spec.resourceRef`.

## Claim vs Composite: The Key Difference

```
Namespace: team-a
  XRC (DatabaseClaim)
    name: my-db
    spec:
      storageGB: 20
    status:
      connectionDetails:
        secretRef: my-db-conn   ← per-namespace Secret

Cluster scope
  XR (XDatabase)
    name: team-a-my-db-abc123
    spec:
      storageGB: 20
      claimRef: team-a/my-db
    status:
      atProvider: ...
```

Claims allow multi-tenancy: each team works in their namespace and sees only their claims. The cluster-scoped XRs and Managed Resources are managed by the platform team and are invisible to developers unless granted RBAC.

## Reconciliation Flow

1. Developer applies an XRC in `team-a`.
2. Core controller creates the matching XR at cluster scope.
3. Crossplane selects the matching `Composition` based on `compositeTypeRef` and optionally `compositionSelector`.
4. The Composition's pipeline runs (patch-and-transform or function pipeline), producing desired-state specs for each composed resource.
5. Provider controllers observe the Managed Resources and reconcile them against external systems.
6. Status conditions bubble back up: MR → XR → XRC.

## Status Conditions

Crossplane defines two key conditions on XRs and XRCs:

- **Synced**: the last reconciliation attempt succeeded (the control loop ran without error)
- **Ready**: all composed resources are Ready (providers have confirmed the external resource exists and is healthy)

A claim is fully provisioned only when both `Synced=True` and `Ready=True`.
