# Challenge 01 — Install provider-kubernetes and Configure ProviderConfig

## Context

Crossplane has already been installed in the `crossplane-system` namespace by `setup.sh`. Your job is to wire up `provider-kubernetes` so the cluster can manage Kubernetes resources through Crossplane's managed resource model.

## Objectives

1. Install `provider-kubernetes` from the Upbound registry.
2. Grant the provider's ServiceAccount sufficient RBAC to manage resources cluster-wide.
3. Create a `ProviderConfig` named `in-cluster` that uses `InjectedIdentity` as its credential source.
4. Confirm the Provider is Installed and Healthy, and the ProviderConfig exists.

## What You Need to Create

### 1. Provider

```yaml
apiVersion: pkg.crossplane.io/v1
kind: Provider
metadata:
  name: provider-kubernetes
spec:
  package: xpkg.upbound.io/crossplane-contrib/provider-kubernetes:v0.14.1
```

### 2. DeploymentRuntimeConfig (grants the SA)

The provider needs a `DeploymentRuntimeConfig` to name its ServiceAccount, then a `ClusterRoleBinding` to give it permissions:

```yaml
apiVersion: pkg.crossplane.io/v1beta1
kind: DeploymentRuntimeConfig
metadata:
  name: provider-kubernetes-config
spec:
  serviceAccountTemplate:
    metadata:
      name: provider-kubernetes
```

```yaml
apiVersion: rbac.authorization.k8s.io/v1
kind: ClusterRoleBinding
metadata:
  name: provider-kubernetes-admin
roleRef:
  apiGroup: rbac.authorization.k8s.io
  kind: ClusterRole
  name: cluster-admin
subjects:
  - kind: ServiceAccount
    name: provider-kubernetes
    namespace: crossplane-system
```

Then reference the config in the Provider:
```yaml
spec:
  package: xpkg.upbound.io/crossplane-contrib/provider-kubernetes:v0.14.1
  runtimeConfigRef:
    name: provider-kubernetes-config
```

### 3. ProviderConfig

```yaml
apiVersion: kubernetes.crossplane.io/v1alpha1
kind: ProviderConfig
metadata:
  name: in-cluster
spec:
  credentials:
    source: InjectedIdentity
```

## Verification

Once all three objects are applied, run `verify.sh`. It checks:
- Provider `provider-kubernetes` is Installed and Healthy
- ProviderConfig `in-cluster` exists

**Hint:** The provider pod takes ~60 seconds to pull and start. Watch with `kubectl get provider provider-kubernetes -w` until `HEALTHY=True`.
