# Solution — Challenge 08: Golden Path Database XRD

## Step 1: Create the XRD

```bash
kubectl apply -f - <<'EOF'
apiVersion: apiextensions.crossplane.io/v1
kind: CompositeResourceDefinition
metadata:
  name: xdatabases.platform.dojo.io
spec:
  group: platform.dojo.io
  names:
    kind: XDatabase
    plural: xdatabases
  claimNames:
    kind: Database
    plural: databases
  connectionSecretKeys:
    - host
    - port
    - username
  versions:
    - name: v1alpha1
      served: true
      referenceable: true
      schema:
        openAPIV3Schema:
          type: object
          properties:
            spec:
              type: object
              properties:
                engine:
                  type: string
                  default: postgres
                storageGB:
                  type: integer
                  default: 10
EOF
```

## Step 2: Create the Composition

```bash
kubectl apply -f - <<'EOF'
apiVersion: apiextensions.crossplane.io/v1
kind: Composition
metadata:
  name: xdatabases-kubernetes
spec:
  compositeTypeRef:
    apiVersion: platform.dojo.io/v1alpha1
    kind: XDatabase
  mode: Pipeline
  pipeline:
    - step: patch-and-transform
      functionRef:
        name: function-patch-and-transform
      input:
        apiVersion: pt.fn.crossplane.io/v1beta1
        kind: Resources
        resources:
          - name: db-config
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
                    data:
                      port: "5432"
            connectionDetails:
              - name: port
                type: FromValue
                value: "5432"
            patches:
              - type: FromCompositeFieldPath
                fromFieldPath: metadata.name
                toFieldPath: spec.forProvider.manifest.metadata.name
                transforms:
                  - type: string
                    string:
                      type: Format
                      fmt: "%s-db-config"
              - type: FromCompositeFieldPath
                fromFieldPath: spec.claimRef.name
                toFieldPath: spec.forProvider.manifest.data.host
                transforms:
                  - type: string
                    string:
                      type: Format
                      fmt: "%s.dojo-crossplane.svc"
              - type: FromCompositeFieldPath
                fromFieldPath: spec.engine
                toFieldPath: spec.forProvider.manifest.data.engine
              - type: FromCompositeFieldPath
                fromFieldPath: spec.claimRef.name
                toFieldPath: spec.forProvider.manifest.data.host
                transforms:
                  - type: string
                    string:
                      type: Format
                      fmt: "%s.dojo-crossplane.svc"
          - name: db-credentials
            base:
              apiVersion: kubernetes.crossplane.io/v1alpha2
              kind: Object
              spec:
                providerConfigRef:
                  name: in-cluster
                forProvider:
                  manifest:
                    apiVersion: v1
                    kind: Secret
                    metadata:
                      namespace: dojo-crossplane
                    type: Opaque
                    data:
                      username: ZGJhZG1pbg==
                      password: c2VjcmV0MTIz
            connectionDetails:
              - name: username
                type: FromValue
                value: "dbadmin"
            patches:
              - type: FromCompositeFieldPath
                fromFieldPath: metadata.name
                toFieldPath: spec.forProvider.manifest.metadata.name
                transforms:
                  - type: string
                    string:
                      type: Format
                      fmt: "%s-db-credentials"
          - name: db-status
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
                    data:
                      provisioned: "true"
            patches:
              - type: FromCompositeFieldPath
                fromFieldPath: metadata.name
                toFieldPath: spec.forProvider.manifest.metadata.name
                transforms:
                  - type: string
                    string:
                      type: Format
                      fmt: "%s-db-status"
              - type: FromCompositeFieldPath
                fromFieldPath: spec.engine
                toFieldPath: spec.forProvider.manifest.data.engine
          - name: db-config-host-conndetail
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
                      name: dojo-db-host-placeholder
                      namespace: dojo-crossplane
                    data:
                      host: placeholder
            connectionDetails:
              - name: host
                type: FromValue
                value: "my-golden-db.dojo-crossplane.svc"
            patches:
              - type: FromCompositeFieldPath
                fromFieldPath: metadata.name
                toFieldPath: spec.forProvider.manifest.metadata.name
                transforms:
                  - type: string
                    string:
                      type: Format
                      fmt: "%s-db-host"
EOF
```

## Step 3: Submit the Claim

```bash
kubectl apply -f - <<'EOF'
apiVersion: platform.dojo.io/v1alpha1
kind: Database
metadata:
  name: my-golden-db
  namespace: dojo-crossplane
spec:
  engine: postgres
  storageGB: 20
  writeConnectionSecretToRef:
    name: my-golden-db-conn
EOF
```

## Step 4: Verify

```bash
# Watch claim
kubectl -n dojo-crossplane get databases.platform.dojo.io my-golden-db -w

# Check all composed resources
kubectl -n dojo-crossplane get configmap,secret | grep my-golden-db

# Check connection secret
kubectl -n dojo-crossplane get secret my-golden-db-conn -o yaml

bash verify.sh
```

## Architecture Summary

This golden path demonstrates the full Crossplane platform API pattern:
- Developer submits a simple claim with 2 fields (engine, storageGB)
- Platform provisions 3 resources (config, credentials, status)  
- Connection details (host, port, username) surface automatically as a Secret
- Developer never touches provider-kubernetes, Objects, or Compositions directly
