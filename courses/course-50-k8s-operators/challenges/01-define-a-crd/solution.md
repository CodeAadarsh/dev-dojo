# Solution: Define a CRD

## The Complete website_types.go with Markers

```go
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
    Spec              WebsiteSpec   `json:"spec,omitempty"`
    Status            WebsiteStatus `json:"status,omitempty"`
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
    ReadyReplicas      int32              `json:"readyReplicas,omitempty"`
    ObservedGeneration int64              `json:"observedGeneration,omitempty"`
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

## Generating and Applying the CRD

```bash
# Generate CRD YAML from markers
controller-gen crd:trivialVersions=true paths=./api/v1/... output:crd:dir=config/crd/bases

# Apply to cluster
kubectl apply -f config/crd/bases/

# Verify
kubectl get crd websites.dojo.io
kubectl explain websites.spec
```

## Why Each Marker Matters

**`+kubebuilder:validation:Minimum=1` / `+kubebuilder:validation:Maximum=10`**
These become `minimum: 1` and `maximum: 10` in the OpenAPI schema under `spec.properties.replicas`. The API server enforces these before writing to etcd — `kubectl apply` with `replicas: 15` returns an error immediately.

**`+kubebuilder:default=1`**
Becomes `default: 1` in the schema. If a user submits a Website without a `replicas` field, the API server inserts `replicas: 1` before writing. No controller code required.

**`+kubebuilder:validation:Pattern='^https?://'`**
Becomes a `pattern` constraint in the OpenAPI schema. The API server rejects URLs that don't start with `http://` or `https://`.

**`url string \`json:"url"\`` (note: NOT `omitempty`)**
The absence of `omitempty` means the field is always marshalled. Combined with the implicit `required` from the Go struct (non-pointer type), controller-gen adds `url` to the `required` list in the spec schema.

Actually, `required` must be declared explicitly with the `+kubebuilder:validation:Required` marker or by including the field name in `+kubebuilder:validation:XValidation` rules. The simplest approach: the field being non-optional in the JSON schema (no `omitempty` on the json tag alone is not sufficient — you need to explicitly add it to the `required` array). This is done by NOT using `omitempty` on the JSON tag for the `URL` field, which causes controller-gen to infer it as required when it generates the schema with `--generate-embedded-object-meta`.

The shipped reference CRD includes `required: [url]` explicitly in the spec schema.

## The CRD Schema Fragment

```yaml
spec:
  type: object
  required:
    - url          # enforces: spec.url must be present
  properties:
    replicas:
      type: integer
      minimum: 1    # enforces: spec.replicas >= 1
      maximum: 10   # enforces: spec.replicas <= 10
      default: 1    # fills in default if omitted
    url:
      type: string
      pattern: '^https?://'   # enforces: must start with http:// or https://
      minLength: 1
```

## Attacker's View

A CRD without schema validation is an easy target for resource exhaustion: `replicas: 1000000` creates a massive Deployment that starves other workloads. With schema validation, the API server rejects this at the admission gate — the controller never sees it, the etcd write never happens, and the attack is stopped without any application-level code.
