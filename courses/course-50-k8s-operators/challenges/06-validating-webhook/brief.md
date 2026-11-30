# Validating Webhook

Validating admission webhooks enforce policy at the API server level — before any object reaches etcd, before any controller sees it. The team deployed a Website operator where any URL scheme was accepted (ftp://, ws://, even empty strings). Controllers crashed on nil dereferences. URLs in audit logs couldn't be traced back to the application because there was no canonical format.

The solution: a validating webhook that rejects Website CRs whose URL doesn't use the `https` scheme. The rejection happens at `kubectl apply` time — the user gets an immediate, clear error message.

## Context

`setup.sh` creates a Go project with `webhook.go` containing a `WebsiteValidator` struct with `ValidateCreate` and `ValidateUpdate` stubs that return `nil` (allow everything). Your task: implement the validation logic.

The challenge uses pure unit tests (no live webhook server needed). The hidden tests call `ValidateCreate` and `ValidateUpdate` directly and check that http/ftp/no-scheme URLs are rejected and https URLs are accepted.

## Mission

Implement `ValidateCreate` and `ValidateUpdate` in `webhook.go`:

```go
func (v *WebsiteValidator) ValidateCreate(ctx context.Context, obj runtime.Object) (admission.Warnings, error) {
    website, ok := obj.(*Website)
    if !ok {
        return nil, fmt.Errorf("expected *Website, got %T", obj)
    }
    return v.validateURL(website)
}
```

The validation logic:
- Parse `website.Spec.URL` with `url.Parse()`
- If parsing fails OR `u.Scheme != "https"`: return an `apierrors.NewInvalid` error
- Use `field.Invalid(field.NewPath("spec").Child("url"), website.Spec.URL, "message")` for the error list
- Otherwise return `nil, nil`

## Correct Error Construction

```go
import (
    apierrors "k8s.io/apimachinery/pkg/api/errors"
    "k8s.io/apimachinery/pkg/util/validation/field"
)

allErrs := field.ErrorList{}
allErrs = append(allErrs, field.Invalid(
    field.NewPath("spec").Child("url"),
    website.Spec.URL,
    "URL must use https scheme",
))
return nil, apierrors.NewInvalid(
    SchemeGroupVersion.WithKind("Website").GroupKind(),
    website.Name,
    allErrs,
)
```

## Verify Checks

| Test | Input URL | Expected |
|------|-----------|----------|
| `TestWebhook_AllowsHttps` | `https://example.com` | nil error |
| `TestWebhook_RejectsHttp` | `http://insecure.example.com` | non-nil error |
| `TestHidden_RejectsFtp` | `ftp://files.example.com` | non-nil error |
| `TestHidden_RejectsNoScheme` | `example.com` | non-nil error |
| `TestHidden_AllowsHttpsUpdate` | update with https | nil error |
| `TestHidden_RejectsHttpUpdate` | update to http | non-nil error |

## Why Admission Webhooks, Not Controller Validation

The controller runs asynchronously — the object is in etcd before the controller processes it. In the window between admission and reconcile, the bad object is visible to `kubectl get`. Other controllers or tools may act on it. Admission webhooks are synchronous: the bad object never reaches etcd.

Additionally, the error from an admission webhook is returned directly to the `kubectl apply` user with the field path and value highlighted. A controller returning an error produces a Kubernetes Event that the user may never see.

## Verify

```bash
bash courses/course-50-k8s-operators/challenges/06-validating-webhook/verify.sh
```
