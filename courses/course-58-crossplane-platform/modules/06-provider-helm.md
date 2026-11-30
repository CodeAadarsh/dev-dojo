# Module 6 — provider-helm

## What provider-helm Does

`provider-helm` manages Helm releases as Crossplane managed resources. The `Release` kind mirrors what `helm install`/`helm upgrade` does, but driven by Kubernetes reconciliation: the provider continuously ensures the Helm release matches the declared spec, drifting back if someone runs `helm upgrade` manually.

This provider is the standard way to compose Helm-based applications into Crossplane platform APIs.

## Installation

```yaml
apiVersion: pkg.crossplane.io/v1
kind: Provider
metadata:
  name: provider-helm
spec:
  package: xpkg.upbound.io/crossplane-contrib/provider-helm:v0.19.0
  runtimeConfigRef:
    name: provider-helm-sa
---
apiVersion: pkg.crossplane.io/v1beta1
kind: DeploymentRuntimeConfig
metadata:
  name: provider-helm-sa
spec:
  serviceAccountTemplate:
    metadata:
      name: provider-helm
---
apiVersion: rbac.authorization.k8s.io/v1
kind: ClusterRoleBinding
metadata:
  name: provider-helm-admin
roleRef:
  apiGroup: rbac.authorization.k8s.io
  kind: ClusterRole
  name: cluster-admin
subjects:
  - kind: ServiceAccount
    name: provider-helm
    namespace: crossplane-system
```

## ProviderConfig

```yaml
apiVersion: helm.crossplane.io/v1beta1
kind: ProviderConfig
metadata:
  name: in-cluster
spec:
  credentials:
    source: InjectedIdentity
```

For remote clusters, provide a kubeconfig Secret and use `source: Secret`.

## The Release Resource

```yaml
apiVersion: helm.crossplane.io/v1beta1
kind: Release
metadata:
  name: redis-prod
spec:
  providerConfigRef:
    name: in-cluster
  forProvider:
    chart:
      name: redis
      repository: https://charts.bitnami.com/bitnami
      version: "19.6.4"       # always pin; never use a floating version
    namespace: redis-prod
    values:
      auth:
        enabled: false
      master:
        persistence:
          size: 8Gi
      replica:
        replicaCount: 2
    set:
      - name: fullnameOverride
        value: redis
```

### Chart Source Options

| Field | Description |
|-------|-------------|
| `chart.name` + `chart.repository` | Pull from a Helm repository |
| `chart.url` | Pull from a direct chart archive URL |
| `chart.pullSecretRef` | Reference a Secret with repository credentials |

### Values Merging

Values are layered in this order (later wins):
1. Chart defaults (`values.yaml`)
2. `spec.forProvider.values` (inline YAML object)
3. `spec.forProvider.valuesFrom` (from ConfigMap or Secret keys)
4. `spec.forProvider.set` (individual key=value overrides)

```yaml
valuesFrom:
  - configMapKeyRef:
      name: redis-overrides
      namespace: crossplane-system
      key: values.yaml
      optional: false
  - secretKeyRef:
      name: redis-auth
      namespace: crossplane-system
      key: values.yaml
      optional: false
```

## Patching Chart Values in Compositions

The most common use-case: a developer provides a size (small/medium/large) in their claim, and the Composition maps that to actual Helm chart values.

```yaml
resources:
  - name: redis-release
    base:
      apiVersion: helm.crossplane.io/v1beta1
      kind: Release
      spec:
        providerConfigRef:
          name: in-cluster
        forProvider:
          chart:
            name: redis
            repository: https://charts.bitnami.com/bitnami
            version: "19.6.4"
          namespace: placeholder
          values:
            master:
              persistence:
                size: "1Gi"
    patches:
      - type: FromCompositeFieldPath
        fromFieldPath: metadata.name
        toFieldPath: spec.forProvider.namespace
        transforms:
          - type: string
            string:
              type: Format
              fmt: "redis-%s"
      - type: FromCompositeFieldPath
        fromFieldPath: spec.storageGB
        toFieldPath: spec.forProvider.values.master.persistence.size
        transforms:
          - type: string
            string:
              type: Format
              fmt: "%dGi"
```

## Connection Details from Helm Releases

provider-helm can extract connection details from resources created by the chart:

```yaml
spec:
  connectionDetails:
    - apiVersion: v1
      kind: Service
      name: redis-master
      namespace: redis-prod
      fieldPath: spec.clusterIP
      toConnectionSecretKey: endpoint
```

## Watching Release Status

```bash
# List all Helm releases managed by Crossplane
kubectl get release

# Check if a release is synced and ready
kubectl get release redis-prod -o jsonpath='{.status.conditions}'

# See the Helm revision number
kubectl get release redis-prod -o jsonpath='{.status.atProvider.revision}'

# Full chart metadata
kubectl describe release redis-prod
```

## Rollback and Upgrade Strategies

provider-helm respects `spec.rollbackLimit` (default 10). If a Helm upgrade fails, the provider marks the Release as `Synced=False` and the previous revision remains in place — identical to `helm upgrade --atomic`.

```yaml
spec:
  forProvider:
    skipCreateNamespace: false
    wait: true                    # wait for all resources to be Ready
    waitTimeout: "5m"
    patchesFrom: []
```

## Anti-Patterns

- Never use `chart.version: *` or omit the version — the provider will re-install on every reconciliation when the latest version changes.
- Avoid storing chart values in the claim schema directly (leaks provider details) — map from abstract fields using transforms.
- Do not mix provider-helm and manual `helm upgrade` on the same release — Crossplane will revert manual changes on the next reconciliation cycle.
