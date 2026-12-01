# Challenge 07 — Conditional Resource with function-go-templating

## Context

`setup.sh` installs `function-go-templating` and creates the `XDojoApp` XRD with a `spec.enableDebug` boolean field. Your task is to write a Composition that uses `function-go-templating` to conditionally create a `debug-config` ConfigMap only when `spec.enableDebug: true`.

## Objectives

1. Create a Composition for `XDojoApp` using `function-go-templating`.
2. The template must create a `debug-config` ConfigMap in `dojo-crossplane` **only if** `spec.enableDebug` is `true`.
3. Submit claim `debug-enabled-app` with `spec.enableDebug: true`.
4. Confirm the `debug-config-debug-enabled-app` ConfigMap was created.
5. Run `verify.sh`.

## Composition Template

The key is the conditional block inside the Go template:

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
```

## Important Details

- The annotation `gotemplating.fn.crossplane.io/composition-resource-name` is **required**. Without it, Crossplane cannot track the composed resource across reconciliations.
- If `enableDebug` is false or omitted, the template produces no output for that block, so the Object is not created (or is deleted if it previously existed).
- The XR name is available as `.observed.composite.resource.metadata.name`.

## Claims to Test

```yaml
# Claim with debug enabled:
apiVersion: platform.dojo.io/v1alpha1
kind: DojoApp
metadata:
  name: debug-enabled-app
  namespace: dojo-crossplane
spec:
  appName: debug-test
  enableDebug: true
```

## What verify.sh checks

1. DojoApp claim `debug-enabled-app` in `dojo-crossplane` is Synced.
2. ConfigMap `debug-config-debug-enabled-app` exists in `dojo-crossplane` (the template created it because `enableDebug=true`).
3. ConfigMap has `data.debug=true`.
