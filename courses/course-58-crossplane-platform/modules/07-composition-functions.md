# Module 7 — Composition Functions

## Why Functions Exist

The original patch-and-transform system works well for simple field mappings, but it cannot express:
- Conditional resource creation (create resource X only if claim field Y is set)
- Loops over lists (create one Object per item in a list)
- Complex string templating beyond `fmt`
- Arbitrary logic requiring a real programming language

Composition Functions solve this. A Function is a gRPC server packaged as a Crossplane package. The Composition runtime calls it with the current XR + observed composed resources and receives a desired state response.

## Function Pipeline Architecture

```
XR spec + status
      │
      ▼
  Step 1: function-patch-and-transform
      │   returns: desired state for static resources
      ▼
  Step 2: function-go-templating
      │   returns: desired state for conditional/dynamic resources
      ▼
  Step 3: function-auto-ready (optional)
      │   sets XR Ready=True when all composed resources are Ready
      ▼
Final desired state → Crossplane core applies to cluster
```

Each function receives the full context (XR, observed state, desired state from previous steps) and returns updated desired state. Functions are composable: each step can build on or modify what the previous step produced.

## Installing Functions

```yaml
apiVersion: pkg.crossplane.io/v1beta1
kind: Function
metadata:
  name: function-patch-and-transform
spec:
  package: xpkg.upbound.io/crossplane-contrib/function-patch-and-transform:v0.8.0
---
apiVersion: pkg.crossplane.io/v1beta1
kind: Function
metadata:
  name: function-go-templating
spec:
  package: xpkg.upbound.io/crossplane-contrib/function-go-templating:v0.7.0
```

Check installation:
```bash
kubectl get function
# NAME                           INSTALLED   HEALTHY   PACKAGE
# function-patch-and-transform   True        True      ...
# function-go-templating         True        True      ...
```

## function-patch-and-transform

This function reimplements the legacy `Resources` mode as a Pipeline step. The input is a `pt.fn.crossplane.io/v1beta1 Resources` object embedded in the pipeline step:

```yaml
pipeline:
  - step: patch-and-transform
    functionRef:
      name: function-patch-and-transform
    input:
      apiVersion: pt.fn.crossplane.io/v1beta1
      kind: Resources
      resources:
        - name: app-namespace
          base:
            apiVersion: kubernetes.crossplane.io/v1alpha2
            kind: Object
            spec:
              providerConfigRef:
                name: in-cluster
              forProvider:
                manifest:
                  apiVersion: v1
                  kind: Namespace
                  metadata:
                    name: placeholder
          patches:
            - type: FromCompositeFieldPath
              fromFieldPath: spec.teamName
              toFieldPath: spec.forProvider.manifest.metadata.name
              transforms:
                - type: string
                  string:
                    type: Format
                    fmt: "team-%s"
```

## function-go-templating

This function evaluates Go templates to generate Kubernetes objects. It is the most flexible standard function.

```yaml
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
          {{ if .observed.composite.resource.spec.enableMonitoring }}
          ---
          apiVersion: kubernetes.crossplane.io/v1alpha2
          kind: Object
          metadata:
            name: {{ .observed.composite.resource.metadata.name }}-servicemonitor
            annotations:
              gotemplating.fn.crossplane.io/composition-resource-name: servicemonitor
          spec:
            providerConfigRef:
              name: in-cluster
            forProvider:
              manifest:
                apiVersion: monitoring.coreos.com/v1
                kind: ServiceMonitor
                metadata:
                  name: {{ .observed.composite.resource.metadata.name }}
                  namespace: {{ .observed.composite.resource.spec.namespace }}
                spec:
                  selector:
                    matchLabels:
                      app: {{ .observed.composite.resource.metadata.name }}
                  endpoints:
                    - port: metrics
          {{ end }}
```

### Template Context

Inside the template, the following variables are available:

| Variable | Description |
|----------|-------------|
| `.observed.composite.resource` | The XR object (full spec + metadata + status) |
| `.observed.resources` | Map of observed composed resources by name |
| `.desired.composite.resource` | The desired XR state (can be modified) |
| `.desired.resources` | Map of desired composed resources (can be modified) |
| `.context` | Context data (EnvironmentConfig, etc.) |

### Resource Naming in Templates

Each generated object needs a unique name for Crossplane's bookkeeping. Use the annotation:
```yaml
annotations:
  gotemplating.fn.crossplane.io/composition-resource-name: my-unique-name
```

Without this annotation, Crossplane cannot track which desired object corresponds to which observed object, causing churn.

## function-auto-ready

A simple function that sets `Ready=True` on the XR when all composed resources have `Ready=True`:

```yaml
pipeline:
  - step: automatically-detect-ready-composed-resources
    functionRef:
      name: function-auto-ready
```

Without this, you must set XR readiness manually in a previous function step or via patch.

## Custom Functions

You can write your own function in any language that speaks gRPC. The function SDK is available for Go and Python.

A custom function implements one RPC method: `RunFunction(RunFunctionRequest) RunFunctionResponse`. The request contains the full pipeline context; the response contains desired state changes.

```go
func (f *Function) RunFunction(_ context.Context, req *fnv1.RunFunctionRequest) (*fnv1.RunFunctionResponse, error) {
    rsp := function.NewResponse(req)
    xr, err := request.GetObservedCompositeResource(req)
    // ... read XR fields, build desired composed resources ...
    return rsp, nil
}
```

Package your function as an OCI image with the crossplane Function package format and install it like any other function.

## Debugging Functions

```bash
# Check function pod logs
kubectl logs -n crossplane-system -l pkg.crossplane.io/revision=function-go-templating-* --tail=100

# See function input/output for a specific XR
kubectl describe xapp my-xr | grep -A 20 "Events:"

# Common: template syntax error — the function returns an error in its response
# and Crossplane sets Synced=False on the XR with the template error message
```
