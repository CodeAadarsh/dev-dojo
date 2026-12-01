# Challenge 02 — Object Managed Resource: Sync a ConfigMap

## Context

`setup.sh` has ensured Crossplane is running and provider-kubernetes is installed with an `in-cluster` ProviderConfig. Your task is to create a Crossplane `Object` managed resource that manages a ConfigMap.

## Objectives

1. Create an `Object` managed resource named `dojo-app-config`.
2. The Object's manifest must create a `ConfigMap` named `dojo-app-config` in namespace `dojo-crossplane`.
3. The ConfigMap must have the key `APP_ENV` with value `production`.
4. Wait until the Object's `Synced` condition is `True`.
5. Run `verify.sh` to claim your flag.

## Object Manifest Template

```yaml
apiVersion: kubernetes.crossplane.io/v1alpha2
kind: Object
metadata:
  name: dojo-app-config
spec:
  providerConfigRef:
    name: in-cluster
  forProvider:
    manifest:
      apiVersion: v1
      kind: ConfigMap
      metadata:
        name: dojo-app-config
        namespace: dojo-crossplane
      data:
        APP_ENV: production
```

## Key Concepts

- The `Object` name (`dojo-app-config`) is the Crossplane MR name — it lives at cluster scope.
- The `spec.forProvider.manifest.metadata.name` is the actual ConfigMap name that gets created.
- The provider continuously reconciles: if someone deletes the ConfigMap directly, the provider recreates it.

## Checking Status

```bash
# Watch the Object until Synced
kubectl get object dojo-app-config -w

# See full conditions
kubectl describe object dojo-app-config

# Verify the ConfigMap was created
kubectl -n dojo-crossplane get configmap dojo-app-config
```

## What verify.sh checks

1. Object `dojo-app-config` exists at cluster scope.
2. Object's `Synced` condition is `True`.
3. ConfigMap `dojo-app-config` exists in namespace `dojo-crossplane`.
4. ConfigMap has key `APP_ENV=production`.
