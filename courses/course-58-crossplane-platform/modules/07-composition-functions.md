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

## Debugging Composition Functions

Function pipeline failures surface as `Synced=False` on the XR; the error message comes directly from the failing function's response.

| Symptom | Likely cause | Fix |
|---------|-------------|-----|
| XR `Synced=False` with "template: ... error" | A Go template syntax error in a `function-go-templating` step | Check the exact error in `kubectl describe xr <name>`; validate the template locally with `go template` or `crossplane beta render` |
| Composed resource deleted and recreated every reconciliation | Missing `gotemplating.fn.crossplane.io/composition-resource-name` annotation on template output | Add a unique stable annotation to every generated object in the template |
| Function pod not starting | Function package image cannot be pulled, or the gRPC server crashed on startup | Run `kubectl get function` and check `HEALTHY` column; view pod logs in `crossplane-system` |
| Template produces no resources for conditional block | Template condition evaluated to `false`; check the XR field being tested | Add a debug resource that always renders, or use `crossplane beta render` to trace the template output |
| `function-auto-ready` not setting XR `Ready=True` | `function-auto-ready` is not the last step in the pipeline, or a composed resource has no `Ready` condition | Move `function-auto-ready` to the last pipeline step; check that all composed MRs report a `Ready` condition |
| Pipeline step produces desired state but it's overwritten by the next step | A downstream step replaces the full desired state instead of merging into it | Each step should only modify the resources it owns — patch specific keys rather than replacing entire objects |
| Custom function returns gRPC error | Bug in the function's `RunFunction` implementation | Check function pod logs; test the function locally using the crossplane function SDK's test harness |

### Diagnose each

```bash
# Check all installed functions
kubectl get function -o wide

# View function pod logs for gRPC errors
kubectl logs -n crossplane-system \
  -l pkg.crossplane.io/revision=function-go-templating-* --tail=100

# See function pipeline error on a specific XR
kubectl describe xr <name> | grep -A 30 "Conditions"

# Render a Composition locally without a cluster (dry run)
crossplane beta render xr.yaml composition.yaml functions.yaml

# Check events on the XR for step-level errors
kubectl get events --field-selector involvedObject.name=<xr-name>
```

## Checkpoint

You're ready for the next module when you can, without looking anything up:

1. Explain why Composition Functions were introduced — what three things can they do that the legacy `Resources` mode patch-and-transform cannot?
2. Describe the function pipeline architecture: what does each step receive as input, and what does it return?
3. Explain the five template variables available inside a `function-go-templating` template (`.observed.composite.resource`, `.observed.resources`, `.desired.composite.resource`, `.desired.resources`, `.context`).
4. Describe what `function-auto-ready` does and why it must be the last step in the pipeline.
5. Explain the purpose of the `gotemplating.fn.crossplane.io/composition-resource-name` annotation and what happens without it.
6. Describe how `function-patch-and-transform` in Pipeline mode differs from the legacy `Resources` mode — functionally they are the same, so what is the actual advantage of Pipeline mode?
7. Explain how to write a custom function — what gRPC method must it implement and what SDK is available?
8. Describe how to debug a template that isn't producing the expected resources — what tool helps you trace function output without a cluster?

➡ Next: Module 8 — Platform API Design
