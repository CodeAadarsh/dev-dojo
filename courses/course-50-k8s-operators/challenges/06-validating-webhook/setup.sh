#!/usr/bin/env bash
# setup.sh for 06-validating-webhook
set -euo pipefail

SLUG="06-validating-webhook"
WORK="$HOME/.kube-dojo-work/course-50/$SLUG"
mkdir -p "$WORK"

ctx=$(kubectl config current-context 2>/dev/null || echo "none")
if [ "$ctx" != "kind-dojo" ]; then
  echo "NOTE: current context is '$ctx'. This challenge uses envtest (no live cluster required for the core logic)."
fi

cat > "$WORK/go.mod" << 'EOF'
module github.com/dojo/website-webhook

go 1.22

require (
	k8s.io/api v0.29.3
	k8s.io/apimachinery v0.29.3
	sigs.k8s.io/controller-runtime v0.17.3
)
EOF

cat > "$WORK/website_types.go" << 'GOEOF'
package websitewebhook

import (
	appsv1 "k8s.io/api/apps/v1"
	corev1 "k8s.io/api/core/v1"
	metav1 "k8s.io/apimachinery/pkg/apis/meta/v1"
	"k8s.io/apimachinery/pkg/runtime"
	"k8s.io/apimachinery/pkg/runtime/schema"
)

var SchemeGroupVersion = schema.GroupVersion{Group: "dojo.io", Version: "v1"}

type Website struct {
	metav1.TypeMeta   `json:",inline"`
	metav1.ObjectMeta `json:"metadata,omitempty"`
	Spec              WebsiteSpec   `json:"spec,omitempty"`
	Status            WebsiteStatus `json:"status,omitempty"`
}
type WebsiteSpec struct {
	Replicas int32  `json:"replicas"`
	URL      string `json:"url"`
}
type WebsiteStatus struct{}

func (w *Website) DeepCopyObject() runtime.Object { out := *w; return &out }

type WebsiteList struct {
	metav1.TypeMeta `json:",inline"`
	metav1.ListMeta `json:"metadata,omitempty"`
	Items           []Website `json:"items"`
}
func (w *WebsiteList) DeepCopyObject() runtime.Object {
	out := *w; out.Items = make([]Website, len(w.Items)); copy(out.Items, w.Items); return &out
}

func NewScheme() *runtime.Scheme {
	s := runtime.NewScheme()
	_ = appsv1.AddToScheme(s)
	_ = corev1.AddToScheme(s)
	s.AddKnownTypes(SchemeGroupVersion, &Website{}, &WebsiteList{})
	metav1.AddToGroupVersion(s, SchemeGroupVersion)
	return s
}
GOEOF

cat > "$WORK/webhook.go" << 'GOEOF'
package websitewebhook

import (
	"context"

	"k8s.io/apimachinery/pkg/runtime"
	"sigs.k8s.io/controller-runtime/pkg/webhook/admission"
)

// WebsiteValidator implements the validating admission webhook for Website objects.
// It rejects Website CRs whose URL scheme is not "https".
type WebsiteValidator struct{}

// ValidateCreate validates a new Website.
// Return an error (use apierrors.NewInvalid with field.ErrorList) if the URL is not https.
// Return nil to allow the create.
func (v *WebsiteValidator) ValidateCreate(ctx context.Context, obj runtime.Object) (admission.Warnings, error) {
	// TODO: implement
	// website, ok := obj.(*Website)
	// if !ok { return nil, fmt.Errorf("expected *Website") }
	// validate website.Spec.URL — reject if not https
	return nil, nil
}

// ValidateUpdate validates an update to an existing Website.
// Same URL scheme check applies.
func (v *WebsiteValidator) ValidateUpdate(ctx context.Context, oldObj, newObj runtime.Object) (admission.Warnings, error) {
	// TODO: implement (same validation as create)
	return nil, nil
}

// ValidateDelete allows all deletes.
func (v *WebsiteValidator) ValidateDelete(ctx context.Context, obj runtime.Object) (admission.Warnings, error) {
	return nil, nil
}
GOEOF

cat > "$WORK/webhook_test.go" << 'GOEOF'
package websitewebhook

import (
	"context"
	"testing"

	metav1 "k8s.io/apimachinery/pkg/apis/meta/v1"
)

func TestWebhook_AllowsHttps(t *testing.T) {
	v := &WebsiteValidator{}
	w := &Website{
		ObjectMeta: metav1.ObjectMeta{Name: "ok", Namespace: "dojo-operators"},
		Spec:       WebsiteSpec{Replicas: 1, URL: "https://example.com"},
	}
	_, err := v.ValidateCreate(context.Background(), w)
	if err != nil {
		t.Errorf("https URL should be allowed, got error: %v", err)
	}
}

func TestWebhook_RejectsHttp(t *testing.T) {
	v := &WebsiteValidator{}
	w := &Website{
		ObjectMeta: metav1.ObjectMeta{Name: "bad", Namespace: "dojo-operators"},
		Spec:       WebsiteSpec{Replicas: 1, URL: "http://insecure.example.com"},
	}
	_, err := v.ValidateCreate(context.Background(), w)
	if err == nil {
		t.Error("http URL should be rejected, but got nil error")
	}
}
GOEOF

echo ""
echo "Work directory : $WORK"
echo ""
echo "Task: Implement ValidateCreate and ValidateUpdate in webhook.go"
echo "      Reject URLs that do not start with 'https://'"
echo "      Use field.Invalid from k8s.io/apimachinery/pkg/util/validation/field"
echo "      and apierrors.NewInvalid from k8s.io/apimachinery/pkg/api/errors"
echo ""
echo "cd $WORK && go mod tidy && go test ./..."
echo "bash courses/course-50-k8s-operators/challenges/06-validating-webhook/verify.sh"
