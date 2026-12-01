# Solution — Challenge 03: XRD Claim Binding

## Step 1: Create the XRD

```bash
kubectl apply -f - <<'EOF'
apiVersion: apiextensions.crossplane.io/v1
kind: CompositeResourceDefinition
metadata:
  name: xdojoapps.platform.dojo.io
spec:
  group: platform.dojo.io
  names:
    kind: XDojoApp
    plural: xdojoapps
  claimNames:
    kind: DojoApp
    plural: dojoapps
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
              required: [appName]
              properties:
                appName:
                  type: string
EOF
```

Wait for it to be Established:
```bash
kubectl get xrd xdojoapps.platform.dojo.io -w
# ESTABLISHED should become True within ~10 seconds
```

## Step 2: Create the Composition

```bash
kubectl apply -f - <<'EOF'
apiVersion: apiextensions.crossplane.io/v1
kind: Composition
metadata:
  name: xdojoapps-kubernetes
spec:
  compositeTypeRef:
    apiVersion: platform.dojo.io/v1alpha1
    kind: XDojoApp
  mode: Pipeline
  pipeline:
    - step: patch-and-transform
      functionRef:
        name: function-patch-and-transform
      input:
        apiVersion: pt.fn.crossplane.io/v1beta1
        kind: Resources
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
                fromFieldPath: spec.appName
                toFieldPath: spec.forProvider.manifest.metadata.name
              - type: FromCompositeFieldPath
                fromFieldPath: spec.appName
                toFieldPath: spec.forProvider.manifest.data.APP_NAME
EOF
```

## Step 3: Submit the Claim

```bash
kubectl apply -f - <<'EOF'
apiVersion: platform.dojo.io/v1alpha1
kind: DojoApp
metadata:
  name: my-app
  namespace: dojo-crossplane
spec:
  appName: hello-world
EOF
```

## Step 4: Wait and Verify

```bash
# Watch the claim bind
kubectl -n dojo-crossplane get dojoapps.platform.dojo.io my-app -w

# Run the verifier
bash verify.sh
```

## Why This Works

When the DojoApp claim is applied:
1. Crossplane detects the XRD for `DojoApp` and creates a cluster-scoped `XDojoApp`.
2. It finds the Composition targeting `XDojoApp` and runs the pipeline.
3. The pipeline creates an `Object` managed resource for the ConfigMap.
4. The claim's `spec.resourceRef` is set to the XR name, completing the binding.
