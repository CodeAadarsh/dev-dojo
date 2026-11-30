# Admission Webhooks

Cert-manager's validating webhook rejects Certificate objects with duplicate DNS names or unreachable ACME servers before they reach etcd — the user gets an immediate, actionable error message instead of a reconcile loop that silently fails later. OPA Gatekeeper's mutating webhook injects resource limits on every Pod that lacks them, enforcing policy without requiring every developer to remember. These patterns are only possible with admission webhooks. They are also the most dangerous component in an operator — a webhook that is down or misconfigured can prevent any new workloads from being scheduled, bringing the cluster to a halt.

---

## 1. The Admission Flow

Every mutating and CREATE/UPDATE/DELETE request goes through admission webhooks before reaching etcd:

```
kubectl apply -f website.yaml
       │
       ▼
kube-apiserver
       │
       ├── 1. Authentication (who are you?)
       ├── 2. Authorization (are you allowed to create Website?)
       ├── 3. Mutating admission webhooks (run sequentially, in order)
       │       └── WebsiteMutatingWebhook: sets spec.replicas=1 if unset
       │           (each webhook returns a JSONPatch with the modifications)
       │
       ├── 4. Object is modified with the patches
       │
       ├── 5. Validating admission webhooks (run in parallel)
       │       └── WebsiteValidatingWebhook: rejects if url doesn't start with https
       │           (each webhook returns Allow or Deny)
       │
       ├── 6. OpenAPI v3 schema validation (from the CRD)
       │
       └── 7. Write to etcd
```

Key ordering rule: **mutation before validation**. If your validator relies on a field being set, it can rely on the mutating webhook having already set defaults. This is the basis for the "default + validate" pattern.

---

## 2. Validating Webhook Implementation

Kubebuilder generates webhook scaffolding with `kubebuilder create webhook`:

```bash
kubebuilder create webhook --group dojo --version v1 --kind Website \
  --defaulting --programmatic-validation
```

This creates `api/v1/website_webhook.go`:

```go
// api/v1/website_webhook.go
package v1

import (
    "context"
    "fmt"
    "net/url"
    "strings"

    apierrors "k8s.io/apimachinery/pkg/api/errors"
    "k8s.io/apimachinery/pkg/runtime"
    "k8s.io/apimachinery/pkg/util/validation/field"
    ctrl "sigs.k8s.io/controller-runtime"
    "sigs.k8s.io/controller-runtime/pkg/webhook"
    "sigs.k8s.io/controller-runtime/pkg/webhook/admission"
)

// SetupWebhookWithManager registers the webhook handlers with the manager.
func (r *Website) SetupWebhookWithManager(mgr ctrl.Manager) error {
    return ctrl.NewWebhookManagedBy(mgr).
        For(r).
        Complete()
}

// +kubebuilder:webhook:path=/mutate-dojo-io-v1-website,mutating=true,failurePolicy=fail,sideEffects=None,groups=dojo.io,resources=websites,verbs=create;update,versions=v1,name=mwebsite.kb.io,admissionReviewVersions=v1

var _ webhook.Defaulter = &Website{}

// Default implements webhook.Defaulter — the mutating webhook.
func (r *Website) Default() {
    if r.Spec.Replicas == 0 {
        r.Spec.Replicas = 1
    }
    // Normalize the URL: trim trailing slash for consistency.
    r.Spec.URL = strings.TrimRight(r.Spec.URL, "/")
}

// +kubebuilder:webhook:path=/validate-dojo-io-v1-website,mutating=false,failurePolicy=fail,sideEffects=None,groups=dojo.io,resources=websites,verbs=create;update,versions=v1,name=vwebsite.kb.io,admissionReviewVersions=v1

var _ webhook.Validator = &Website{}

// ValidateCreate implements webhook.Validator.
func (r *Website) ValidateCreate() (admission.Warnings, error) {
    return r.validateWebsite()
}

// ValidateUpdate implements webhook.Validator.
func (r *Website) ValidateUpdate(old runtime.Object) (admission.Warnings, error) {
    return r.validateWebsite()
}

// ValidateDelete implements webhook.Validator.
func (r *Website) ValidateDelete() (admission.Warnings, error) {
    return nil, nil // allow all deletes
}

func (r *Website) validateWebsite() (admission.Warnings, error) {
    var allErrs field.ErrorList

    // Validate URL scheme: must be https (not http or anything else).
    u, err := url.Parse(r.Spec.URL)
    if err != nil {
        allErrs = append(allErrs, field.Invalid(
            field.NewPath("spec").Child("url"),
            r.Spec.URL,
            fmt.Sprintf("invalid URL: %v", err),
        ))
    } else if u.Scheme != "https" {
        allErrs = append(allErrs, field.Invalid(
            field.NewPath("spec").Child("url"),
            r.Spec.URL,
            "URL must use https scheme; http is not permitted",
        ))
    }

    // Validate replicas range (belt + suspenders — CRD schema also enforces this).
    if r.Spec.Replicas < 1 || r.Spec.Replicas > 10 {
        allErrs = append(allErrs, field.Invalid(
            field.NewPath("spec").Child("replicas"),
            r.Spec.Replicas,
            "replicas must be between 1 and 10",
        ))
    }

    if len(allErrs) > 0 {
        return nil, apierrors.NewInvalid(
            r.GroupVersionKind().GroupKind(),
            r.Name,
            allErrs,
        )
    }
    return nil, nil
}
```

---

## 3. The WebhookConfiguration YAML

The API server needs to know where to send admission requests. The webhook configuration YAML (generated by `make manifests` from the `+kubebuilder:webhook` markers):

```yaml
apiVersion: admissionregistration.k8s.io/v1
kind: ValidatingWebhookConfiguration
metadata:
  name: website-operator-validating-webhook-configuration
  annotations:
    # cert-manager injects the CA bundle into this annotation target
    cert-manager.io/inject-ca-from: dojo-operators/website-operator-serving-cert
webhooks:
  - name: vwebsite.kb.io
    clientConfig:
      service:
        name: website-operator-webhook-service
        namespace: dojo-operators
        path: /validate-dojo-io-v1-website
    rules:
      - apiGroups: ["dojo.io"]
        apiVersions: ["v1"]
        operations: ["CREATE", "UPDATE"]
        resources: ["websites"]
    failurePolicy: Fail
    sideEffects: None
    admissionReviewVersions: ["v1"]
    timeoutSeconds: 5
```

---

## 4. Certificate Management

The webhook server needs a TLS certificate that the kube-apiserver trusts. Three options:

**Option 1: cert-manager (recommended)**

```yaml
# Certificate resource for the webhook server
apiVersion: cert-manager.io/v1
kind: Certificate
metadata:
  name: website-operator-serving-cert
  namespace: dojo-operators
spec:
  dnsNames:
    - website-operator-webhook-service.dojo-operators.svc
    - website-operator-webhook-service.dojo-operators.svc.cluster.local
  issuerRef:
    kind: Issuer
    name: website-operator-selfsigned-issuer
  secretName: website-operator-webhook-server-cert
---
apiVersion: cert-manager.io/v1
kind: Issuer
metadata:
  name: website-operator-selfsigned-issuer
  namespace: dojo-operators
spec:
  selfSigned: {}
```

The cert-manager `inject-ca-from` annotation on the WebhookConfiguration causes cert-manager to inject the correct `caBundle` into the webhook configuration automatically, so the API server can verify the webhook's TLS certificate.

**Option 2: kubebuilder local certificate (dev only)**

Kubebuilder can generate a self-signed cert at startup. Not suitable for production — the cert is in-memory and lost on restart.

**Option 3: manual certificate management**

Generate a CA + server cert, create a Secret, and mount it. Set `caBundle` manually in the webhook configuration. Update annually (or use cert rotation tooling).

---

## 5. failurePolicy and the Webhook-Down Trap

```
failurePolicy: Fail   → if webhook is unreachable or returns an error,
                         the admission request is DENIED
                         
failurePolicy: Ignore → if webhook is unreachable or returns an error,
                         the admission request is ALLOWED
```

**The deadlock scenario with failurePolicy=Fail:**

1. Your mutating webhook is deployed with `failurePolicy: Fail`
2. The webhook Pod is Evicted (node pressure, OOM)
3. Kubernetes tries to schedule a new webhook Pod
4. Scheduling a Pod requires the admission webhook to run
5. The admission webhook (the one being scheduled) is not running
6. All Pod creation is blocked → the webhook Pod can never be scheduled
7. The cluster cannot create any new Pods

Prevention:
```yaml
webhooks:
  - name: vwebsite.kb.io
    # Only intercept requests matching this selector.
    # Exclude the system namespaces and the operator's own namespace.
    namespaceSelector:
      matchExpressions:
        - key: kubernetes.io/metadata.name
          operator: NotIn
          values: ["kube-system", "kube-public", "cert-manager", "dojo-operators"]
    failurePolicy: Fail
    timeoutSeconds: 5
```

The `namespaceSelector` exempts system namespaces from the webhook. The operator's own namespace (`dojo-operators`) is also exempted so the webhook Pod can be (re)created even when the webhook is down.

```
Webhook configuration                 Cluster impact
─────────────────────────────────────────────────────
failurePolicy: Fail, no selector  →   ENTIRE CLUSTER blocked when webhook is down
failurePolicy: Fail, namespaceSelector→  User namespaces blocked; system + operator NS unaffected
failurePolicy: Ignore             →   Webhook down = validation skipped (bad CRs sneak through)
```

---

## 6. Webhook Ordering and Dry-Run

**Mutating webhook ordering:** multiple mutating webhooks for the same resource run sequentially, in registration order. The order is determined by the `name` in the webhook configuration (alphabetical by webhook configuration object name). To control order explicitly, name your webhook configurations with numeric prefixes: `00-defaults-webhook`, `10-policy-webhook`.

**Dry-run handling:** `kubectl apply --dry-run=server` sends a dry-run admission request (the object is validated but not persisted). Your webhook must handle this correctly:

```go
func (r *WebsiteWebhookHandler) Handle(ctx context.Context, req admission.Request) admission.Response {
    // Check if this is a dry-run request.
    if req.DryRun != nil && *req.DryRun {
        // For pure validation: proceed normally, no side effects to skip.
        // For webhooks with external side effects (e.g., registering in an external system):
        // SKIP the external call.
        return r.validate(req) // just validate, no external registration
    }
    return r.validateAndRegister(req) // validate + register in external system
}
```

The `sideEffects: None` in the webhook configuration tells the API server "this webhook has no side effects even on dry-run." If your webhook does have side effects, use `sideEffects: NoneOnDryRun` and ensure your code skips them when `req.DryRun == true`.

---

## 7. The Low-Level Webhook Interface

For custom webhook logic that doesn't fit the kubebuilder Defaulter/Validator pattern, use the admission.Handler interface directly:

```go
import (
    "context"
    "encoding/json"
    "net/http"

    corev1 "k8s.io/api/core/v1"
    "sigs.k8s.io/controller-runtime/pkg/webhook/admission"
    websitev1 "github.com/dojo/website-operator/api/v1"
)

type WebsiteAnnotationDefaulter struct {
    decoder admission.Decoder
}

func (h *WebsiteAnnotationDefaulter) Handle(ctx context.Context, req admission.Request) admission.Response {
    website := &websitev1.Website{}
    if err := h.decoder.Decode(req, website); err != nil {
        return admission.Errored(http.StatusBadRequest, err)
    }

    // Inject a default annotation if absent.
    if website.Annotations == nil {
        website.Annotations = map[string]string{}
    }
    if _, ok := website.Annotations["dojo.io/created-by"]; !ok {
        website.Annotations["dojo.io/created-by"] = req.UserInfo.Username
    }

    marshaled, err := json.Marshal(website)
    if err != nil {
        return admission.Errored(http.StatusInternalServerError, err)
    }
    return admission.PatchResponseFromRaw(req.Object.Raw, marshaled)
}

func (h *WebsiteAnnotationDefaulter) InjectDecoder(d admission.Decoder) error {
    h.decoder = d
    return nil
}

// Register in cmd/main.go:
// mgr.GetWebhookServer().Register("/mutate-annotate-website", &admission.Webhook{Handler: &WebsiteAnnotationDefaulter{}})
```

---

## Debugging

| Symptom | Likely cause | Fix |
|---------|-------------|-----|
| All Pod creation fails with "connection refused" or timeout | Webhook is down with failurePolicy=Fail and no namespace exemption | Add namespaceSelector to exempt kube-system and operator namespace; redeploy webhook |
| `kubectl apply` returns "x509: certificate signed by unknown authority" | caBundle in webhook configuration doesn't match the cert the webhook server is using | Re-inject the CA: if using cert-manager, delete and recreate the Certificate; manually update `caBundle` field |
| Webhook rejects valid objects after CRD version upgrade | Webhook is validating against old struct fields that changed in the new version | Redeploy the operator with the updated webhook handler after CRD version change |
| Dry-run request (`kubectl apply --dry-run=server`) triggers external side effects | Webhook not checking `req.DryRun` before calling external API | Add `if req.DryRun != nil && *req.DryRun { return validateOnly() }` |
| `ValidateUpdate` called but old object is missing fields (nil pointer) | Casting `old runtime.Object` without checking the type | Use type assertion with ok check: `oldWebsite, ok := old.(*websitev1.Website); if !ok { ... }` |
| Webhook configuration applied but webhook not called | webhook path in configuration doesn't match the path registered with `mgr.GetWebhookServer().Register()` | Verify path string matches exactly; `kubebuilder create webhook` generates consistent paths |

---

## Checkpoint

**1. What is the difference between a mutating and a validating webhook? Which runs first?**

A mutating webhook can modify the object — it returns a JSON patch. A validating webhook can only allow or deny — it cannot modify the object. Mutating webhooks run first (sequentially), then validating webhooks run (in parallel). This ordering enables the "default then validate" pattern: the mutating webhook sets defaults, and the validating webhook can rely on those defaults being present.

**2. What is `failurePolicy: Fail` and why is it dangerous without a namespace selector?**

`failurePolicy: Fail` means: if the webhook is unreachable or returns an error, the admission request is denied. Without a namespace selector, this applies to ALL namespaces including `kube-system` and the operator's own namespace. If the webhook Pod is evicted, Kubernetes cannot schedule a replacement (scheduling requires admission which requires the webhook which is down). The cluster deadlocks. Exempt system namespaces and the operator's namespace using `namespaceSelector`.

**3. How does cert-manager simplify webhook TLS certificate management?**

Cert-manager automates cert issuance and renewal. You create a `Certificate` resource with the webhook's service DNS name; cert-manager issues a certificate from an `Issuer` and stores it in a Secret. The `cert-manager.io/inject-ca-from` annotation on the WebhookConfiguration causes cert-manager to automatically update the `caBundle` field whenever the certificate is renewed. Without cert-manager, you must manually rotate the certificate, update the caBundle, and restart the webhook server.

**4. What does `sideEffects: None` in a webhook configuration mean?**

It tells the API server that this webhook has no side effects on dry-run requests. The API server can call it during dry-run operations without risk of permanent side effects (like writing to an external database or registering a DNS entry). Webhooks with `sideEffects: None` or `NoneOnDryRun` can be called during dry-run; webhooks with `sideEffects: Some` will NOT be called during dry-run.

**5. Why are field.ErrorList and apierrors.NewInvalid the correct way to return validation errors?**

They produce structured validation error responses that include the field path, the invalid value, and a reason. The client (`kubectl apply`) parses these and displays them in a human-readable format: `Website.dojo.io "my-site" is invalid: spec.url: Invalid value: "http://...": URL must use https scheme`. Returning a plain Go error produces an internal server error response with no field context.

**6. What does a mutating webhook returning `admission.PatchResponseFromRaw(original, modified)` do?**

It computes the JSON patch (RFC 6902) between the original object bytes and the modified object bytes, and includes that patch in the admission response. The API server applies the patch to the object before passing it to validating webhooks and writing to etcd. This is how defaulting works: marshal the modified struct → compute diff → patch.

➡ Next up: **Production Operators** — maturity model, leader election, envtest, and real operators to study.
