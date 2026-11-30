# CRDs and the API Machinery

The CloudNativePG operator defines a `Cluster` CRD — a PostgreSQL cluster as a Kubernetes object. Creating a `Cluster` with `spec.instances: 3` is enough to get a three-node Postgres cluster with replication, PVCs, and failover. None of this would be possible without CustomResourceDefinitions teaching the API server about entirely new resource types. This module explains how CRDs work from the API server's perspective: schema validation, subresources, versioning, and the structural schema rules that determine whether the API server accepts or rejects your type definition.

---

## 1. What a CRD Is

A CustomResourceDefinition is itself a Kubernetes resource (kind: `CustomResourceDefinition`, group: `apiextensions.k8s.io`). Applying a CRD to the cluster teaches the API server about a new group/version/resource (GVR) triple. After the CRD is applied:

- `kubectl get websites` works
- `kubectl apply -f website.yaml` creates a Website object
- The object is stored in etcd under the CRD's group and version
- The API server enforces the CRD's schema at admission time

The CRD does not contain any logic. It is purely a schema declaration. The logic lives in the controller that watches Website objects.

A CRD identifies the resource by three things:
- **Group**: the API group, e.g., `dojo.io` (your domain)
- **Version**: `v1`, `v1beta1`, `v1alpha1`
- **Kind**: `Website` (the PascalCase name)
- **Resource**: `websites` (the lowercase plural — auto-derived by default)

```
API group: dojo.io
Version:   v1
Kind:      Website
Resource:  websites

kubectl get websites.dojo.io        # fully qualified
kubectl get websites                # works if unambiguous
```

---

## 2. OpenAPI v3 Schema Validation

The most important feature of a CRD is its schema. The API server validates every incoming object against the CRD's OpenAPI v3 schema *before* writing to etcd — no controller involvement required. Invalid objects are rejected at the client, not discovered at reconcile time.

The Website CRD for this course declares:

```yaml
apiVersion: apiextensions.k8s.io/v1
kind: CustomResourceDefinition
metadata:
  name: websites.dojo.io
spec:
  group: dojo.io
  names:
    kind: Website
    listKind: WebsiteList
    plural: websites
    singular: website
    categories:
      - dojo
  scope: Namespaced
  versions:
    - name: v1
      served: true
      storage: true
      schema:
        openAPIV3Schema:
          type: object
          properties:
            spec:
              type: object
              required:
                - url
              properties:
                replicas:
                  type: integer
                  minimum: 1
                  maximum: 10
                  default: 1
                url:
                  type: string
                  pattern: '^https?://'
                  minLength: 1
            status:
              type: object
              properties:
                readyReplicas:
                  type: integer
                observedGeneration:
                  type: integer
                  format: int64
                conditions:
                  type: array
                  items:
                    type: object
                    properties:
                      type:
                        type: string
                      status:
                        type: string
                      reason:
                        type: string
                      message:
                        type: string
                      lastTransitionTime:
                        type: string
                        format: date-time
                      observedGeneration:
                        type: integer
                        format: int64
      subresources:
        status: {}
      additionalPrinterColumns:
        - name: URL
          type: string
          jsonPath: .spec.url
        - name: Replicas
          type: integer
          jsonPath: .spec.replicas
        - name: Ready
          type: integer
          jsonPath: .status.readyReplicas
        - name: Age
          type: date
          jsonPath: .metadata.creationTimestamp
```

Key validation rules:
- `spec.url` is `required` (the `required` array under `spec` properties)
- `spec.replicas` has `minimum: 1, maximum: 10, default: 1` — the default is applied by the API server if the field is omitted
- `spec.url` has a `pattern` matching `^https?://` — the API server enforces the regex

```bash
# This fails at the API server — no controller needed
$ kubectl apply -f - <<EOF
apiVersion: dojo.io/v1
kind: Website
metadata:
  name: bad-website
  namespace: dojo-operators
spec:
  replicas: 50
  url: https://example.com
EOF
# Error: Website.dojo.io "bad-website" is invalid:
#   spec.replicas: Invalid value: 50: spec.replicas in body should be less than or equal to 10
```

---

## 3. The Website Go Type with Kubebuilder Markers

Kubebuilder generates the CRD YAML from Go struct annotations called **markers**. Markers are Go comments in a specific format (`// +kubebuilder:...`). Running `controller-gen` reads these markers and produces the CRD YAML.

```go
// api/v1/website_types.go
package v1

import (
    metav1 "k8s.io/apimachinery/pkg/apis/meta/v1"
)

// +kubebuilder:object:root=true
// +kubebuilder:subresource:status
// +kubebuilder:resource:scope=Namespaced,categories=dojo,shortName=ws
// +kubebuilder:printcolumn:name="URL",type="string",JSONPath=".spec.url"
// +kubebuilder:printcolumn:name="Replicas",type="integer",JSONPath=".spec.replicas"
// +kubebuilder:printcolumn:name="Ready",type="integer",JSONPath=".status.readyReplicas"
// +kubebuilder:printcolumn:name="Age",type="date",JSONPath=".metadata.creationTimestamp"

// Website manages a Deployment and Service for a web application.
type Website struct {
    metav1.TypeMeta   `json:",inline"`
    metav1.ObjectMeta `json:"metadata,omitempty"`

    Spec   WebsiteSpec   `json:"spec,omitempty"`
    Status WebsiteStatus `json:"status,omitempty"`
}

type WebsiteSpec struct {
    // Replicas is the number of pod replicas for the backing Deployment.
    // +kubebuilder:validation:Minimum=1
    // +kubebuilder:validation:Maximum=10
    // +kubebuilder:default=1
    Replicas int32 `json:"replicas,omitempty"`

    // URL is the web address this Website serves. Must start with http:// or https://.
    // +kubebuilder:validation:Pattern=`^https?://`
    // +kubebuilder:validation:MinLength=1
    URL string `json:"url"`
}

type WebsiteStatus struct {
    // ReadyReplicas is the count of Deployment replicas in the Ready state.
    ReadyReplicas int32 `json:"readyReplicas,omitempty"`

    // ObservedGeneration is the .metadata.generation the controller last reconciled.
    // If this is less than .metadata.generation, the controller has not yet processed
    // the latest spec change.
    ObservedGeneration int64 `json:"observedGeneration,omitempty"`

    // Conditions reflect the current state of the Website.
    // +listType=map
    // +listMapKey=type
    Conditions []metav1.Condition `json:"conditions,omitempty" patchStrategy:"merge" patchMergeKey:"type"`
}

// +kubebuilder:object:root=true

// WebsiteList contains a list of Website objects.
type WebsiteList struct {
    metav1.TypeMeta `json:",inline"`
    metav1.ListMeta `json:"metadata,omitempty"`
    Items           []Website `json:"items"`
}

func init() {
    SchemeBuilder.Register(&Website{}, &WebsiteList{})
}
```

Marker semantics:

| Marker | Generated behavior |
|--------|-------------------|
| `+kubebuilder:object:root=true` | Registers Website as a root API type with its own REST endpoint |
| `+kubebuilder:subresource:status` | Adds a /status subresource; status writes use a separate API path |
| `+kubebuilder:resource:scope=Namespaced` | Objects exist within a namespace (not cluster-wide) |
| `+kubebuilder:resource:categories=dojo` | `kubectl get dojo` lists Websites alongside other dojo-category resources |
| `+kubebuilder:resource:shortName=ws` | Enables `kubectl get ws` as a shortcut |
| `+kubebuilder:validation:Minimum=1` | Injects `minimum: 1` into the OpenAPI schema for this field |
| `+kubebuilder:default=1` | Sets the field default if omitted; encoded in the CRD schema, enforced by the API server |
| `+kubebuilder:printcolumn` | Adds an extra column to `kubectl get websites` |
| `+listType=map` | Enables strategic merge patch on the conditions slice by the `type` key |

---

## 4. GroupVersion Info and Scheme Registration

```go
// api/v1/groupversion_info.go
package v1

import (
    "k8s.io/apimachinery/pkg/runtime/schema"
    "sigs.k8s.io/controller-runtime/pkg/scheme"
)

var (
    GroupVersion  = schema.GroupVersion{Group: "dojo.io", Version: "v1"}
    SchemeBuilder = &scheme.Builder{GroupVersion: GroupVersion}
    AddToScheme   = SchemeBuilder.AddToScheme
)
```

In `cmd/main.go`:

```go
import (
    websitev1 "github.com/dojo/website-operator/api/v1"
    "k8s.io/apimachinery/pkg/runtime"
    utilruntime "k8s.io/apimachinery/pkg/util/runtime"
    clientgoscheme "k8s.io/client-go/kubernetes/scheme"
)

var scheme = runtime.NewScheme()

func init() {
    utilruntime.Must(clientgoscheme.AddToScheme(scheme)) // adds core/apps/batch etc.
    utilruntime.Must(websitev1.AddToScheme(scheme))       // adds Website CRD type
}
```

If you forget to register your type, the manager panics at startup with: `no kind is registered for the type *v1.Website in scheme`.

---

## 5. The /status Subresource

The `+kubebuilder:subresource:status` marker is not optional in production. Without it:

1. `kubectl apply` on a Website object replaces ALL fields — including status. Any status your controller wrote is overwritten by the client's apply.
2. Any user with `update` permission on Website objects can overwrite status by running `kubectl apply`.

With the status subresource:
1. Status has its own REST endpoint: `PATCH /apis/dojo.io/v1/namespaces/dojo-ops/websites/my-site/status`
2. `kubectl apply` only touches spec/metadata, never status
3. Status writes require a separate RBAC permission: `update websites/status`
4. Your controller must call `r.Status().Update(ctx, &website)` or `r.Status().Patch(ctx, &website, patch)` — NOT `r.Update()`

The failure mode when you use `r.Update()` for status: the API server accepts the call, writes the spec change (if any), and **silently drops the status fields** — the status in etcd is whatever was there before. No error is returned. You will stare at empty status fields for hours.

```
API server request path:

kubectl apply             →  apiserver  →  validating admission  →  etcd
(spec change only)                          webhooks

r.Status().Update()       →  apiserver  →  validating admission  →  etcd
(status subresource)                        (status-aware)
                                                 ↑
                                   Different path, different RBAC
```

---

## 6. CRD Versioning and Conversion

As your CRD evolves, you will add fields, rename things, or restructure the spec. CRDs support multiple versions simultaneously. One version is marked `storage: true` (what's persisted in etcd); others are marked `served: true` (what clients can read/write).

The API server automatically converts between versions using a **conversion webhook** (a separate webhook endpoint). The hub-and-spoke model:

```
v1alpha1  ←──────┐
                 │
v1beta1  ←────── HUB (v1, the storage version) ──────→ v1
                 │
v2alpha1  ←──────┘
```

All conversions go through the hub (the storage version). `v1alpha1` → `v1beta1` goes: `v1alpha1` → `v1` → `v1beta1`. You implement `ConvertTo(hub)` and `ConvertFrom(hub)` on each non-hub version.

For simple field additions (backward-compatible), you don't need a conversion webhook — the API server handles missing fields with defaults. Conversion webhooks are needed when you restructure the schema (rename fields, change types, split a field into two).

---

## 7. Printer Columns and Categories

Printer columns define what `kubectl get websites` shows:

```
$ kubectl get websites -n dojo-operators
NAME          URL                        REPLICAS   READY   AGE
my-site       https://example.com        3          3       5m
staging-site  https://staging.example    1          0       10s
```

Without printer columns, `kubectl get` only shows NAME, READY, STATUS, RESTARTS, AGE — the defaults for pods/deployments. For your CRD, those defaults show nothing useful.

Categories let you group related CRDs:

```
$ kubectl get dojo -n dojo-operators
NAME                  ...
websites/my-site      ...
certificates/my-cert  ...   # if cert-manager CRDs also use category "dojo"
```

This is useful when multiple CRDs form a logical group (like all the CRDs of one operator suite).

---

## 8. Structural Schema Rules

Kubernetes requires that CRD schemas be **structural**: every field must have a type, and the top-level `x-kubernetes-preserve-unknown-fields: true` is prohibited (it disables validation entirely). Non-structural schemas are deprecated and produce warnings.

```yaml
# NON-structural — do not use
spec:
  x-kubernetes-preserve-unknown-fields: true  # disables ALL validation; forbidden in modern CRDs

# Structural — correct
spec:
  type: object
  properties:
    replicas:
      type: integer
  x-kubernetes-preserve-unknown-fields: false  # the default; can be omitted
```

The common mistake: a CRD with a `map[string]interface{}` field in Go generates a schema with `additionalProperties: {}` (which is non-structural). Use a typed struct or `apiextensionsv1.JSON` for truly arbitrary data.

---

## Debugging

| Symptom | Likely cause | Fix |
|---------|-------------|-----|
| `kubectl get websites` → `no matches for kind "Website"` | CRD not applied to cluster | `kubectl apply -f config/crd/bases/`; verify with `kubectl get crd websites.dojo.io` |
| Validation doesn't work (bad values accepted) | `make manifests` not run after changing markers, or CRD YAML in cluster is stale | `make manifests && kubectl apply -f config/crd/bases/` to update the schema |
| Status always empty after controller updates it | Missing `+kubebuilder:subresource:status` marker, or reconciler calls `r.Update()` instead of `r.Status().Update()` | Add marker, re-run `make manifests`, re-apply CRD, switch to `r.Status().Update(ctx, &website)` |
| `no kind is registered for the type *v1.Website` panic | Type not added to the scheme before Manager starts | Add `utilruntime.Must(websitev1.AddToScheme(scheme))` in `init()` or main before `ctrl.NewManager()` |
| `kubectl get ws` returns "no resources found" but `kubectl get websites` works | shortName not set in CRD | Add `+kubebuilder:resource:shortName=ws` to the Website type marker, regenerate |
| CRD accepted but warns "non-structural schema" | A field uses `x-kubernetes-preserve-unknown-fields: true` or has no type | Fix the field type in the Go struct; audit with `controller-gen crd:generateEmbeddedObjectMeta=true` |

---

## Checkpoint

**1. What is a CRD and what does applying one to a Kubernetes cluster actually do?**

A CRD is a Kubernetes resource that teaches the API server about a new group/version/resource triple. After it's applied, the API server starts accepting and storing objects of that type. It creates REST endpoints under `/apis/<group>/<version>/<resource>`. No new binary is deployed — the API server handles all CRUD operations via etcd.

**2. When does OpenAPI v3 schema validation happen, and what are its limits?**

Schema validation happens at admission time — before the object reaches etcd, before any controller sees it. The API server enforces minimum, maximum, pattern, required, enum, and type constraints. The limit: it only validates structure and format, not semantic correctness. "Does this URL actually exist?" is not something the schema can check — that belongs in a validating webhook or the controller.

**3. Why is the /status subresource critical? What breaks if you use `r.Update()` instead of `r.Status().Update()`?**

Without the status subresource, any kubectl apply can overwrite status fields. With it, status has a separate write path requiring separate RBAC. Using `r.Update()` to write status silently drops status fields — the API server accepts the call and writes spec but resets status to what was in etcd. No error is returned, making this a notoriously hard bug to find.

**4. What kubebuilder marker do you use to prevent replicas from being set to 0 or higher than 20?**

```go
// +kubebuilder:validation:Minimum=1
// +kubebuilder:validation:Maximum=20
Replicas int32 `json:"replicas"`
```

**5. What is a structural schema and why does Kubernetes require it?**

A structural schema gives every field a type. Non-structural schemas use `x-kubernetes-preserve-unknown-fields: true` which disables all validation — the API server accepts any object without checking it. Structural schemas enable validation, pruning of unknown fields, defaulting, and are required for conversion webhooks to work correctly.

**6. Explain CRD versioning. When do you need a conversion webhook vs when does the API server handle it automatically?**

The API server automatically handles reading old-version objects stored in etcd (it converts to the requested version using zero-value defaults for missing fields). You need a conversion webhook when the schema changes in a backward-incompatible way: renaming a field, splitting one field into two, changing a type, or restructuring the spec. The hub-and-spoke model makes it possible to support many versions with N (not N²) conversion implementations.

**7. What does `kubectl get dojo` do, and how do you configure it?**

The `dojo` category groups all resources with that category tag. `kubectl get dojo` returns all resources across CRDs that declare `categories: [dojo]`. Configure it with `+kubebuilder:resource:categories=dojo` on the Website type, then run `make manifests` to regenerate the CRD.

➡ Next up: **Controller-Runtime Internals** — SharedIndexInformer, work queues, and why the cache can lie to you.
