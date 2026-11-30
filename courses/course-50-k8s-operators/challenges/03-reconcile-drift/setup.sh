#!/usr/bin/env bash
# setup.sh for 03-reconcile-drift
set -euo pipefail

SLUG="03-reconcile-drift"
WORK="$HOME/.kube-dojo-work/course-50/$SLUG"
mkdir -p "$WORK"

ctx=$(kubectl config current-context 2>/dev/null || echo "none")
if [ "$ctx" != "kind-dojo" ]; then
  echo "NOTE: current context is '$ctx'. This challenge uses go test (no cluster required)."
fi

cat > "$WORK/go.mod" << 'EOF'
module github.com/dojo/website-drift

go 1.22

require (
	k8s.io/api v0.29.3
	k8s.io/apimachinery v0.29.3
	sigs.k8s.io/controller-runtime v0.17.3
)
EOF

cat > "$WORK/website_types.go" << 'GOEOF'
package websitedrift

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

type WebsiteStatus struct {
	ReadyReplicas int32 `json:"readyReplicas,omitempty"`
}

func (w *Website) DeepCopyObject() runtime.Object { out := *w; return &out }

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

func NewScheme() *runtime.Scheme {
	s := runtime.NewScheme()
	_ = appsv1.AddToScheme(s)
	_ = corev1.AddToScheme(s)
	s.AddKnownTypes(SchemeGroupVersion, &Website{}, &WebsiteList{})
	metav1.AddToGroupVersion(s, SchemeGroupVersion)
	return s
}
GOEOF

# Stub reconciler — only creates, does not fix drift (learner must fix this)
cat > "$WORK/reconciler.go" << 'GOEOF'
package websitedrift

import (
	"context"
	"fmt"

	appsv1 "k8s.io/api/apps/v1"
	corev1 "k8s.io/api/core/v1"
	apierrors "k8s.io/apimachinery/pkg/api/errors"
	metav1 "k8s.io/apimachinery/pkg/apis/meta/v1"
	"k8s.io/apimachinery/pkg/runtime"
	"k8s.io/apimachinery/pkg/types"
	ctrl "sigs.k8s.io/controller-runtime"
	"sigs.k8s.io/controller-runtime/pkg/client"
)

type WebsiteReconciler struct {
	client.Client
	Scheme *runtime.Scheme
}

func (r *WebsiteReconciler) Reconcile(ctx context.Context, req ctrl.Request) (ctrl.Result, error) {
	var website Website
	if err := r.Get(ctx, req.NamespacedName, &website); err != nil {
		return ctrl.Result{}, client.IgnoreNotFound(err)
	}
	return ctrl.Result{}, r.reconcileDeployment(ctx, &website)
}

// reconcileDeployment creates the Deployment if absent, but does NOT fix drift.
// BUG: when the Deployment already exists with wrong replicas, this returns nil without fixing it.
// Your task: make this function self-heal replica drift on every reconcile.
func (r *WebsiteReconciler) reconcileDeployment(ctx context.Context, website *Website) error {
	var existing appsv1.Deployment
	err := r.Get(ctx, types.NamespacedName{Name: website.Name, Namespace: website.Namespace}, &existing)
	if apierrors.IsNotFound(err) {
		// Deployment does not exist — create it.
		replicas := website.Spec.Replicas
		deploy := &appsv1.Deployment{
			ObjectMeta: metav1.ObjectMeta{
				Name:      website.Name,
				Namespace: website.Namespace,
			},
			Spec: appsv1.DeploymentSpec{
				Replicas: &replicas,
				Selector: &metav1.LabelSelector{
					MatchLabels: map[string]string{"app": website.Name},
				},
				Template: corev1.PodTemplateSpec{
					ObjectMeta: metav1.ObjectMeta{Labels: map[string]string{"app": website.Name}},
					Spec: corev1.PodSpec{
						Containers: []corev1.Container{
							{Name: "web", Image: "nginx:1.27-alpine"},
						},
					},
				},
			},
		}
		return r.Create(ctx, deploy)
	}
	if err != nil {
		return fmt.Errorf("get deployment: %w", err)
	}
	// TODO: Deployment exists but may have drifted — detect and fix it.
	// Hint: compare existing.Spec.Replicas with website.Spec.Replicas.
	//       If they differ, patch the existing Deployment.
	//       Use client.MergeFrom(existing.DeepCopy()) to create the patch.
	return nil
}
GOEOF

cat > "$WORK/reconciler_test.go" << 'GOEOF'
package websitedrift

import (
	"context"
	"testing"

	appsv1 "k8s.io/api/apps/v1"
	metav1 "k8s.io/apimachinery/pkg/apis/meta/v1"
	"k8s.io/apimachinery/pkg/types"
	ctrl "sigs.k8s.io/controller-runtime"
	"sigs.k8s.io/controller-runtime/pkg/client/fake"
)

func TestReconcile_CreatesDeploy(t *testing.T) {
	scheme := NewScheme()
	c := fake.NewClientBuilder().WithScheme(scheme).Build()
	ctx := context.Background()
	w := &Website{
		TypeMeta:   metav1.TypeMeta{APIVersion: SchemeGroupVersion.String(), Kind: "Website"},
		ObjectMeta: metav1.ObjectMeta{Name: "test", Namespace: "dojo-operators", UID: "uid-1"},
		Spec:       WebsiteSpec{Replicas: 3, URL: "https://example.com"},
	}
	if err := c.Create(ctx, w); err != nil {
		t.Fatalf("create: %v", err)
	}
	r := &WebsiteReconciler{Client: c, Scheme: scheme}
	if _, err := r.Reconcile(ctx, ctrl.Request{
		NamespacedName: types.NamespacedName{Name: "test", Namespace: "dojo-operators"},
	}); err != nil {
		t.Fatalf("Reconcile: %v", err)
	}
	deploy := &appsv1.Deployment{}
	if err := c.Get(ctx, types.NamespacedName{Name: "test", Namespace: "dojo-operators"}, deploy); err != nil {
		t.Fatalf("Deployment not found: %v", err)
	}
	if deploy.Spec.Replicas == nil || *deploy.Spec.Replicas != 3 {
		t.Errorf("want 3 replicas, got %v", deploy.Spec.Replicas)
	}
}
GOEOF

echo ""
echo "Work directory : $WORK"
echo ""
echo "BUG in reconcileDeployment: it creates a Deployment but does not fix replica drift."
echo "Fix: detect when existing replicas != desired replicas and patch the Deployment."
echo ""
echo "cd $WORK && go mod tidy && go test ./..."
echo "bash courses/course-50-k8s-operators/challenges/03-reconcile-drift/verify.sh"
