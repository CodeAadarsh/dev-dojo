# Solution — Challenge 04: Patch Labels to All Composed Resources

## Step 1: Apply the Composition

```bash
kubectl apply -f - <<'EOF'
apiVersion: apiextensions.crossplane.io/v1
kind: Composition
metadata:
  name: xdojoapps-labeled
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
          - name: primary-configmap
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
                      labels: {}
                    data: {}
            patches:
              - type: FromCompositeFieldPath
                fromFieldPath: spec.appName
                toFieldPath: spec.forProvider.manifest.metadata.name
                transforms:
                  - type: string
                    string:
                      type: Format
                      fmt: "%s-primary"
              - type: FromCompositeFieldPath
                fromFieldPath: spec.team
                toFieldPath: spec.forProvider.manifest.metadata.labels[dojo/team]
          - name: secondary-configmap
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
                      labels: {}
                    data: {}
            patches:
              - type: FromCompositeFieldPath
                fromFieldPath: spec.appName
                toFieldPath: spec.forProvider.manifest.metadata.name
                transforms:
                  - type: string
                    string:
                      type: Format
                      fmt: "%s-secondary"
              - type: FromCompositeFieldPath
                fromFieldPath: spec.team
                toFieldPath: spec.forProvider.manifest.metadata.labels[dojo/team]
EOF
```

## Step 2: Submit the Claim

```bash
kubectl apply -f - <<'EOF'
apiVersion: platform.dojo.io/v1alpha1
kind: DojoApp
metadata:
  name: labeled-app
  namespace: dojo-crossplane
spec:
  appName: labeled-app
  team: platform
EOF
```

## Step 3: Verify

```bash
# Watch the claim
kubectl -n dojo-crossplane get dojoapps.platform.dojo.io labeled-app -w

# Check the ConfigMaps
kubectl -n dojo-crossplane get configmap labeled-app-primary -o jsonpath='{.metadata.labels}'
kubectl -n dojo-crossplane get configmap labeled-app-secondary -o jsonpath='{.metadata.labels}'

bash verify.sh
```

## Why the Bracket Notation

`toFieldPath: spec.forProvider.manifest.metadata.labels[dojo/team]`

The `/` in the label key is a special character in JSON Pointer notation. Using square brackets `[key]` escapes it properly in patch-and-transform. Using dot notation `spec.forProvider.manifest.metadata.labels.dojo/team` would be misinterpreted as a path separator.
