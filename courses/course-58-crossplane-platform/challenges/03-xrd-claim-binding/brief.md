# Challenge 03 — XRD Claim Binding

## Context

`setup.sh` prepares the `dojo-crossplane` namespace and installs `function-patch-and-transform`. Your task is to build a minimal but complete Crossplane platform API.

## Objectives

1. Create an `XRD` named `xdojoapps.platform.dojo.io` with claim kind `DojoApp`.
2. Create a `Composition` that provisions an `Object` (a ConfigMap) using `function-patch-and-transform`.
3. Submit a `DojoApp` claim named `my-app` in namespace `dojo-crossplane`.
4. Verify the claim is bound to the composite resource.

## Step 1: XRD

The XRD defines the API. It must:
- Group: `platform.dojo.io`
- Composite kind: `XDojoApp`, plural `xdojoapps`
- Claim kind: `DojoApp`, plural `dojoapps`
- One user field: `spec.appName` (string, required)

```yaml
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
```

## Step 2: Composition

The Composition must:
- Target `platform.dojo.io/v1alpha1 XDojoApp`
- Use Pipeline mode with `function-patch-and-transform`
- Compose one `Object` (a ConfigMap in `dojo-crossplane`) whose name is derived from `spec.appName`

## Step 3: Claim

```yaml
apiVersion: platform.dojo.io/v1alpha1
kind: DojoApp
metadata:
  name: my-app
  namespace: dojo-crossplane
spec:
  appName: hello-world
```

## What verify.sh checks

1. XRD `xdojoapps.platform.dojo.io` is Established.
2. Claim `DojoApp/my-app` in `dojo-crossplane` exists.
3. Claim's `status.conditions[Synced].status = True`.
4. Claim has a `resourceRef` pointing to an XR (binding is complete).
5. The XR exists at cluster scope.
