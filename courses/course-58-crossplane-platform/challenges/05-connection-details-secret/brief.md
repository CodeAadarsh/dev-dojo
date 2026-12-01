# Challenge 05 — Expose Connection Details as a Kubernetes Secret

## Context

`setup.sh` creates the XRD `xdojodbs.platform.dojo.io` with claim kind `DojoDB` and declares the connection key `endpoint`. Your task is to write a Composition that:
1. Creates an `Object` managing a ConfigMap (simulating a database configuration).
2. Uses `spec.connectionDetails` on the Object to extract a value and route it up as a connection detail.
3. The claim then writes the connection detail into a Secret named `my-db-conn` in `dojo-crossplane`.

## XRD Connection Keys

The XRD is already created with:
```yaml
spec:
  connectionSecretKeys:
    - endpoint
```

## Composition Connection Detail Flow

Connection details flow upward:
```
Object (spec.connectionDetails[])
    → Composed resource connection detail output
    → XR connection detail aggregation
    → Claim Secret (writeConnectionSecretToRef)
```

In a Composition using function-patch-and-transform, you declare connection details on each composed resource:

```yaml
resources:
  - name: db-config
    base:
      apiVersion: kubernetes.crossplane.io/v1alpha2
      kind: Object
      spec:
        writeConnectionSecretToRef:
          namespace: crossplane-system
          name: placeholder
        ...
    connectionDetails:
      - fromConnectionSecretKey: endpoint
        name: endpoint
        type: FromValue
        value: "postgres.dojo-crossplane.svc.cluster.local:5432"
```

The `type: FromValue` lets you hardcode a value directly in the Composition (useful for simulating endpoints without a real cloud provider).

## Claim to Submit

```yaml
apiVersion: platform.dojo.io/v1alpha1
kind: DojoDB
metadata:
  name: my-db
  namespace: dojo-crossplane
spec:
  writeConnectionSecretToRef:
    name: my-db-conn
```

## What verify.sh checks

1. DojoDB claim `my-db` in `dojo-crossplane` is Synced.
2. Secret `my-db-conn` exists in `dojo-crossplane`.
3. Secret has key `endpoint` with value `postgres.dojo-crossplane.svc.cluster.local:5432`.
