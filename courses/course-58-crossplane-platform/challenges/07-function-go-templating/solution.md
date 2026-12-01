# Solution — Challenge 07: Conditional Resource with function-go-templating

## Step 1: Create the Composition

```bash
kubectl apply -f - <<'EOF'
apiVersion: apiextensions.crossplane.io/v1
kind: Composition
metadata:
  name: xdojoapps-go-templating
spec:
  compositeTypeRef:
    apiVersion: platform.dojo.io/v1alpha1
    kind: XDojoApp
  mode: Pipeline
  pipeline:
    - step: go-template
      functionRef:
        name: function-go-templating
      input:
        apiVersion: gotemplating.fn.crossplane.io/v1beta1
        kind: GoTemplate
        source: Inline
        inline:
          template: |
            {{ if .observed.composite.resource.spec.enableDebug }}
            ---
            apiVersion: kubernetes.crossplane.io/v1alpha2
            kind: Object
            metadata:
              name: {{ .observed.composite.resource.metadata.name }}-debug
              annotations:
                gotemplating.fn.crossplane.io/composition-resource-name: debug-configmap
            spec:
              providerConfigRef:
                name: in-cluster
              forProvider:
                manifest:
                  apiVersion: v1
                  kind: ConfigMap
                  metadata:
                    name: debug-config-{{ .observed.composite.resource.metadata.name }}
                    namespace: dojo-crossplane
                  data:
                    debug: "true"
                    xr: {{ .observed.composite.resource.metadata.name }}
            {{ end }}
EOF
```

## Step 2: Submit the Claim

```bash
kubectl apply -f - <<'EOF'
apiVersion: platform.dojo.io/v1alpha1
kind: DojoApp
metadata:
  name: debug-enabled-app
  namespace: dojo-crossplane
spec:
  appName: debug-test
  enableDebug: true
  compositionRef:
    name: xdojoapps-go-templating
EOF
```

## Step 3: Watch and Verify

```bash
# Watch claim
kubectl -n dojo-crossplane get dojoapps.platform.dojo.io debug-enabled-app -w

# Get XR name
XR_NAME=$(kubectl -n dojo-crossplane get dojoapps.platform.dojo.io debug-enabled-app \
  -o jsonpath='{.spec.resourceRef.name}')

# Check the conditional ConfigMap
kubectl -n dojo-crossplane get configmap "debug-config-${XR_NAME}"

bash verify.sh
```

## Why the Annotation is Required

```yaml
annotations:
  gotemplating.fn.crossplane.io/composition-resource-name: debug-configmap
```

Crossplane needs a stable identifier to track each composed resource across reconciliations. Without this annotation, every reconcile loop would think the resource is new, delete the old one, and recreate it — causing unnecessary churn and potential data loss.

The annotation value must be unique within the template output for a given XR.

## Conditional Logic

Go templates use `{{ if <condition> }}...{{ end }}`. The condition `.observed.composite.resource.spec.enableDebug` evaluates to true when the boolean field is `true`. When false, the entire block is omitted from the template output, and the Object is not in the desired state — Crossplane deletes it if it previously existed.
