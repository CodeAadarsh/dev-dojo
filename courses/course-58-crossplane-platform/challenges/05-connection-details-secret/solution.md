# Solution — Challenge 05: Connection Details Secret

## Step 1: Create the Composition

```bash
kubectl apply -f - <<'EOF'
apiVersion: apiextensions.crossplane.io/v1
kind: Composition
metadata:
  name: xdojodbs-kubernetes
spec:
  compositeTypeRef:
    apiVersion: platform.dojo.io/v1alpha1
    kind: XDojoDB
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
                      name: dojo-db-config
                      namespace: dojo-crossplane
                    data:
                      host: postgres.dojo-crossplane.svc.cluster.local
                      port: "5432"
            connectionDetails:
              - name: endpoint
                type: FromValue
                value: "postgres.dojo-crossplane.svc.cluster.local:5432"
EOF
```

## Step 2: Submit the Claim

```bash
kubectl apply -f - <<'EOF'
apiVersion: platform.dojo.io/v1alpha1
kind: DojoDB
metadata:
  name: my-db
  namespace: dojo-crossplane
spec:
  writeConnectionSecretToRef:
    name: my-db-conn
EOF
```

## Step 3: Wait and Verify

```bash
# Watch the claim
kubectl -n dojo-crossplane get dojodbs.platform.dojo.io my-db -w

# Check the Secret
kubectl -n dojo-crossplane get secret my-db-conn -o yaml

# Decode the endpoint
kubectl -n dojo-crossplane get secret my-db-conn \
  -o jsonpath='{.data.endpoint}' | base64 -d

bash verify.sh
```

## Why This Works

The `connectionDetails` block in the composed resource definition tells function-patch-and-transform to include a connection detail in the Object's output. `type: FromValue` injects a literal value — no extraction from the resource itself.

Connection details aggregate from composed resources → XR → claim Secret. The XRD's `connectionSecretKeys` controls which keys are allowed through; unlisted keys are silently dropped.

The claim's `spec.writeConnectionSecretToRef.name` tells Crossplane where to write the aggregated Secret in the claim's namespace. Without this field, the Secret is still written but with an auto-generated name.
