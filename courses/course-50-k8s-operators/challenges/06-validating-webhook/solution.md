# Solution: Validating Webhook

## Complete webhook.go Implementation

```go
package websitewebhook

import (
    "context"
    "fmt"
    "net/url"

    apierrors "k8s.io/apimachinery/pkg/api/errors"
    "k8s.io/apimachinery/pkg/runtime"
    "k8s.io/apimachinery/pkg/util/validation/field"
    "sigs.k8s.io/controller-runtime/pkg/webhook/admission"
)

type WebsiteValidator struct{}

func (v *WebsiteValidator) ValidateCreate(ctx context.Context, obj runtime.Object) (admission.Warnings, error) {
    website, ok := obj.(*Website)
    if !ok {
        return nil, fmt.Errorf("expected *Website, got %T", obj)
    }
    return v.validateURL(website)
}

func (v *WebsiteValidator) ValidateUpdate(ctx context.Context, oldObj, newObj runtime.Object) (admission.Warnings, error) {
    website, ok := newObj.(*Website)
    if !ok {
        return nil, fmt.Errorf("expected *Website, got %T", newObj)
    }
    return v.validateURL(website)
}

func (v *WebsiteValidator) ValidateDelete(ctx context.Context, obj runtime.Object) (admission.Warnings, error) {
    return nil, nil
}

func (v *WebsiteValidator) validateURL(website *Website) (admission.Warnings, error) {
    var allErrs field.ErrorList

    u, err := url.Parse(website.Spec.URL)
    if err != nil {
        allErrs = append(allErrs, field.Invalid(
            field.NewPath("spec").Child("url"),
            website.Spec.URL,
            fmt.Sprintf("invalid URL: %v", err),
        ))
    } else if u.Scheme != "https" {
        allErrs = append(allErrs, field.Invalid(
            field.NewPath("spec").Child("url"),
            website.Spec.URL,
            fmt.Sprintf("URL must use https scheme, got %q", u.Scheme),
        ))
    }

    if len(allErrs) > 0 {
        return nil, apierrors.NewInvalid(
            SchemeGroupVersion.WithKind("Website").GroupKind(),
            website.Name,
            allErrs,
        )
    }
    return nil, nil
}
```

## Why field.Invalid and apierrors.NewInvalid

`apierrors.NewInvalid` produces a 422 Unprocessable Entity response with a structured `Status` object. The client (`kubectl apply`) parses this and displays:

```
error: Website.dojo.io "my-site" is invalid:
spec.url: Invalid value: "http://...": URL must use https scheme, got "http"
```

A plain `fmt.Errorf` produces a 500 Internal Server Error response with no field context. The user sees only the error message, not which field is wrong.

## Wiring with the Manager (for a real deployment)

```go
// In cmd/main.go, after creating the manager:
websitev1.SchemeBuilder.Register(&websitev1.Website{}, &websitev1.WebsiteList{})

// Register the webhook handler:
mgr.GetWebhookServer().Register("/validate-dojo-io-v1-website",
    &webhook.Admission{Handler: admission.WithCustomValidator(scheme, &websitev1.Website{}, &WebsiteValidator{})},
)
```
