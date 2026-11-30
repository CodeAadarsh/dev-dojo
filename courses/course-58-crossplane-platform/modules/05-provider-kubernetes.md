# Module 5 — provider-kubernetes

## What provider-kubernetes Does

`provider-kubernetes` manages arbitrary Kubernetes resources through Crossplane's managed resource model. Instead of calling a cloud API, its controller calls the Kubernetes API — either in-cluster (the same cluster) or against a remote cluster specified in the ProviderConfig.

This makes it the most versatile Crossplane provider for platform engineering: you can compose Deployments, Services, ConfigMaps, NetworkPolicies, Namespaces, and any other Kubernetes resource as part of a Crossplane Composition — without writing a custom operator.

## Installation

```yaml
apiVersion: pkg.crossplane.io/v1
kind: Provider
metadata:
  name: provider-kubernetes
spec:
  package: xpkg.upbound.io/crossplane-contrib/provider-kubernetes:v0.14.1
  runtimeConfigRef:
    name: provider-kubernetes-sa
```

The provider needs a ServiceAccount with RBAC permissions to create/read/update/delete the resource types it will manage. For in-cluster management:

```yaml
apiVersion: pkg.crossplane.io/v1beta1
kind: DeploymentRuntimeConfig
metadata:
  name: provider-kubernetes-sa
spec:
  serviceAccountTemplate:
    metadata:
      name: provider-kubernetes
---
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

In production, scope the ClusterRole to only the resources the platform needs to manage, not `cluster-admin`.

## ProviderConfig for In-Cluster Access

```yaml
apiVersion: kubernetes.crossplane.io/v1alpha1
kind: ProviderConfig
metadata:
  name: in-cluster
spec:
  credentials:
    source: InjectedIdentity
```

`InjectedIdentity` uses the provider pod's own ServiceAccount token. No Secret required. This is the standard setup for managing resources in the same cluster.

For remote clusters, use `Secret` as the source and reference a kubeconfig Secret.

## The Object Resource

The `Object` kind is provider-kubernetes's single Managed Resource type. Its `spec.forProvider.manifest` holds a complete Kubernetes resource manifest:

```yaml
apiVersion: kubernetes.crossplane.io/v1alpha2
kind: Object
metadata:
  name: team-a-configmap
spec:
  providerConfigRef:
    name: in-cluster
  forProvider:
    manifest:
      apiVersion: v1
      kind: ConfigMap
      metadata:
        name: app-config
        namespace: team-a
      data:
        DATABASE_HOST: postgres.team-a.svc.cluster.local
        MAX_CONNECTIONS: "20"
```

The provider will create this ConfigMap and keep it in sync. If someone modifies the ConfigMap directly, the provider will revert it on the next reconciliation (default policy: `IsSynced` from spec).

### Object Naming

The `Object`'s `metadata.name` is the Crossplane MR name. The name of the actual Kubernetes resource is in `spec.forProvider.manifest.metadata.name`. These can be different.

### Management Policy for Objects

```yaml
spec:
  managementPolicies:
    - Observe    # only watch, never mutate
```

Use `Observe` to import existing resources into Crossplane's view without taking ownership.

## References — Reading Other Objects

provider-kubernetes supports `spec.references` to read values from other Kubernetes resources and inject them into the manifest:

```yaml
spec:
  references:
    - dependsOn:
        apiVersion: v1
        kind: ConfigMap
        name: cluster-config
        namespace: crossplane-system
      patchesFrom:
        fieldPath: data.clusterDomain
      toFieldPath: spec.forProvider.manifest.data.CLUSTER_DOMAIN
```

This eliminates the need for EnvironmentConfig when the data already lives in a ConfigMap or Secret.

## Connection Details from Objects

You can extract connection details from the managed Kubernetes resource for use in Compositions:

```yaml
spec:
  connectionDetails:
    - apiVersion: v1
      kind: Secret
      name: db-credentials
      namespace: team-a
      fromConnectionSecretKey: password
      toConnectionSecretKey: password
```

This pulls the `password` key from an existing Secret and routes it into the composed resource's connection detail output, which then propagates up to the XR and claim.

## Using Objects in a Composition

Inside a Composition, `Object` resources appear as composed resource bases:

```yaml
resources:
  - name: app-configmap
    base:
      apiVersion: kubernetes.crossplane.io/v1alpha2
      kind: Object
      spec:
        providerConfigRef:
          name: in-cluster
        forProvider:
          manifest:
            apiVersion: v1
            kind: ConfigMap
            metadata:
              namespace: dojo-crossplane
            data: {}
    patches:
      - type: FromCompositeFieldPath
        fromFieldPath: metadata.name
        toFieldPath: spec.forProvider.manifest.metadata.name
        transforms:
          - type: string
            string:
              type: Format
              fmt: "%s-config"
      - type: FromCompositeFieldPath
        fromFieldPath: spec.appVersion
        toFieldPath: spec.forProvider.manifest.data.APP_VERSION
```

## Troubleshooting Objects

```bash
# Check Object sync status
kubectl get object -A

# See why an Object is not syncing
kubectl describe object team-a-configmap

# Common: provider pod lacks RBAC to create the resource type
# Fix: check provider SA ClusterRoleBinding and add missing verbs/resources
kubectl logs -n crossplane-system -l pkg.crossplane.io/revision=provider-kubernetes-* --tail=50
```
