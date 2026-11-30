#!/usr/bin/env bash
# setup.sh for 02-first-reconciler
# Creates a Go project with Website types + reconciler stub.
# Idempotent — re-running overwrites source files.
set -euo pipefail

SLUG="02-first-reconciler"
WORK="$HOME/.kube-dojo-work/course-50/$SLUG"
mkdir -p "$WORK"

ctx=$(kubectl config current-context 2>/dev/null || echo "none")
if [ "$ctx" != "kind-dojo" ]; then
  echo "NOTE: current context is '$ctx'. This challenge uses go test (no cluster required)."
fi

# ── go.mod ────────────────────────────────────────────────────────────────────
cat > "$WORK/go.mod" << 'EOF'
module github.com/dojo/website-reconciler

go 1.22

require (
	k8s.io/api v0.29.3
	k8s.io/apimachinery v0.29.3
	sigs.k8s.io/controller-runtime v0.17.3
)
EOF

# ── website_types.go — provided, do not modify ────────────────────────────────
cat > "$WORK/website_types.go" << 'GOEOF'
package websitereconciler

import (
	appsv1 "k8s.io/api/apps/v1"
	corev1 "k8s.io/api/core/v1"
	metav1 "k8s.io/apimachinery/pkg/apis/meta/v1"
	"k8s.io/apimachinery/pkg/runtime"
	"k8s.io/apimachinery/pkg/runtime/schema"
)

// SchemeGroupVersion is the group/version for the Website type.
var SchemeGroupVersion = schema.GroupVersion{Group: "dojo.io", Version: "v1"}

// Website is the custom resource for this challenge.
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

type WebsiteStatus struct {
	ReadyReplicas int32 `json:"readyReplicas,omitempty"`
}

func (w *Website) DeepCopyObject() runtime.Object {
	out := *w
	out.Spec = w.Spec
	out.Status = w.Status
	return &out
}

type WebsiteList struct {
	metav1.TypeMeta `json:",inline"`
	metav1.ListMeta `json:"metadata,omitempty"`
	Items           []Website `json:"items"`
}

func (w *WebsiteList) DeepCopyObject() runtime.Object {
	out := *w
	out.Items = make([]Website, len(w.Items))
	copy(out.Items, w.Items)
	return &out
}

// NewScheme returns a *runtime.Scheme with Website, appsv1, and corev1 registered.
// Use it to build the fake client: fake.NewClientBuilder().WithScheme(NewScheme()).Build()
func NewScheme() *runtime.Scheme {
	s := runtime.NewScheme()
	_ = appsv1.AddToScheme(s)
	_ = corev1.AddToScheme(s)
	s.AddKnownTypes(SchemeGroupVersion, &Website{}, &WebsiteList{})
	metav1.AddToGroupVersion(s, SchemeGroupVersion)
	return s
}
GOEOF

# ── reconciler.go — implement this ───────────────────────────────────────────
cat > "$WORK/reconciler.go" << 'GOEOF'
package websitereconciler

import (
	"context"

	"k8s.io/apimachinery/pkg/runtime"
	ctrl "sigs.k8s.io/controller-runtime"
	"sigs.k8s.io/controller-runtime/pkg/client"
)

// WebsiteReconciler reconciles Website objects.
type WebsiteReconciler struct {
	client.Client
	Scheme *runtime.Scheme
}

// Reconcile fetches the Website and reconciles its child resources.
//
// Rules:
//  1. If the Website is not found (deleted), return nil — nothing to do.
//  2. Call reconcileDeployment to ensure a Deployment exists with correct replicas.
//  3. Call reconcileService to ensure a Service exists on port 80.
func (r *WebsiteReconciler) Reconcile(ctx context.Context, req ctrl.Request) (ctrl.Result, error) {
	// TODO: implement
	return ctrl.Result{}, nil
}

// reconcileDeployment ensures a Deployment named website.Name exists in website.Namespace.
//
// Requirements:
//   - spec.replicas == website.Spec.Replicas
//   - container name "web", image "nginx:1.27-alpine"
//   - pod selector and template labels: {"app": website.Name}
//   - owner reference via controllerutil.SetControllerReference(website, deploy, r.Scheme)
//   - Use controllerutil.CreateOrUpdate (not Create + Update separately)
func (r *WebsiteReconciler) reconcileDeployment(ctx context.Context, website *Website) error {
	panic("implement me")
}

// reconcileService ensures a ClusterIP Service named website.Name exists in website.Namespace.
//
// Requirements:
//   - selector: {"app": website.Name}
//   - port 80, protocol TCP
//   - owner reference via controllerutil.SetControllerReference(website, svc, r.Scheme)
//   - Use controllerutil.CreateOrUpdate
func (r *WebsiteReconciler) reconcileService(ctx context.Context, website *Website) error {
	panic("implement me")
}
GOEOF

# ── reconciler_test.go — visible smoke test ───────────────────────────────────
cat > "$WORK/reconciler_test.go" << 'GOEOF'
package websitereconciler

import (
	"context"
	"testing"

	appsv1 "k8s.io/api/apps/v1"
	metav1 "k8s.io/apimachinery/pkg/apis/meta/v1"
	"k8s.io/apimachinery/pkg/types"
	ctrl "sigs.k8s.io/controller-runtime"
	"sigs.k8s.io/controller-runtime/pkg/client/fake"
)

func TestReconcile_CreatesDeployment(t *testing.T) {
	scheme := NewScheme()
	c := fake.NewClientBuilder().WithScheme(scheme).Build()
	ctx := context.Background()

	website := &Website{
		TypeMeta: metav1.TypeMeta{
			APIVersion: SchemeGroupVersion.String(),
			Kind:       "Website",
		},
		ObjectMeta: metav1.ObjectMeta{
			Name:      "my-site",
			Namespace: "dojo-operators",
			UID:       "test-uid-1234",
		},
		Spec: WebsiteSpec{Replicas: 2, URL: "https://example.com"},
	}
	if err := c.Create(ctx, website); err != nil {
		t.Fatalf("create website: %v", err)
	}

	r := &WebsiteReconciler{Client: c, Scheme: scheme}
	if _, err := r.Reconcile(ctx, ctrl.Request{
		NamespacedName: types.NamespacedName{Name: "my-site", Namespace: "dojo-operators"},
	}); err != nil {
		t.Fatalf("Reconcile returned error: %v", err)
	}

	deploy := &appsv1.Deployment{}
	if err := c.Get(ctx, types.NamespacedName{Name: "my-site", Namespace: "dojo-operators"}, deploy); err != nil {
		t.Fatalf("expected Deployment to exist after Reconcile: %v", err)
	}
	if deploy.Spec.Replicas == nil || *deploy.Spec.Replicas != 2 {
		got := int32(0)
		if deploy.Spec.Replicas != nil {
			got = *deploy.Spec.Replicas
		}
		t.Errorf("want 2 replicas, got %d", got)
	}
}
GOEOF

echo ""
echo "Work directory : $WORK"
echo ""
echo "Task           : implement Reconcile, reconcileDeployment, and reconcileService in reconciler.go"
echo ""
echo "Prerequisites  : cd $WORK && go mod tidy"
echo "Run tests      : cd $WORK && go test ./..."
echo "Verify + flag  : bash courses/course-50-k8s-operators/challenges/02-first-reconciler/verify.sh"
