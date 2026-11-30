#!/usr/bin/env bash
# setup.sh for 05-status-conditions
set -euo pipefail

SLUG="05-status-conditions"
WORK="$HOME/.kube-dojo-work/course-50/$SLUG"
mkdir -p "$WORK"

ctx=$(kubectl config current-context 2>/dev/null || echo "none")
if [ "$ctx" != "kind-dojo" ]; then
  echo "NOTE: current context is '$ctx'. This challenge uses go test (no cluster required)."
fi

cat > "$WORK/go.mod" << 'EOF'
module github.com/dojo/website-status

go 1.22

require (
	k8s.io/api v0.29.3
	k8s.io/apimachinery v0.29.3
	sigs.k8s.io/controller-runtime v0.17.3
)
EOF

cat > "$WORK/website_types.go" << 'GOEOF'
package websitestatus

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
	ReadyReplicas      int32              `json:"readyReplicas,omitempty"`
	ObservedGeneration int64              `json:"observedGeneration,omitempty"`
	Conditions         []metav1.Condition `json:"conditions,omitempty"`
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

cat > "$WORK/reconciler.go" << 'GOEOF'
package websitestatus

import (
	"context"

	appsv1 "k8s.io/api/apps/v1"
	apierrors "k8s.io/apimachinery/pkg/api/errors"
	metav1 "k8s.io/apimachinery/pkg/apis/meta/v1"
	"k8s.io/apimachinery/pkg/runtime"
	"k8s.io/apimachinery/pkg/types"
	ctrl "sigs.k8s.io/controller-runtime"
	"sigs.k8s.io/controller-runtime/pkg/client"
	"sigs.k8s.io/controller-runtime/pkg/controller/controllerutil"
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
	if err := r.reconcileDeployment(ctx, &website); err != nil {
		return ctrl.Result{}, err
	}
	return ctrl.Result{}, r.updateStatus(ctx, &website)
}

// reconcileDeployment creates/updates the backing Deployment.
func (r *WebsiteReconciler) reconcileDeployment(ctx context.Context, website *Website) error {
	replicas := website.Spec.Replicas
	deploy := &appsv1.Deployment{
		ObjectMeta: metav1.ObjectMeta{Name: website.Name, Namespace: website.Namespace},
	}
	_, err := controllerutil.CreateOrUpdate(ctx, r.Client, deploy, func() error {
		deploy.Spec.Replicas = &replicas
		if deploy.Spec.Selector == nil {
			deploy.Spec.Selector = &metav1.LabelSelector{
				MatchLabels: map[string]string{"app": website.Name},
			}
		}
		return nil
	})
	return err
}

// updateStatus MUST:
//  1. Fetch the current Deployment to read deploy.Status.ReadyReplicas.
//     If not found, set Ready=False, Reason=DeploymentNotFound.
//  2. If ReadyReplicas >= Website.Spec.Replicas: set Ready=True, Reason=DeploymentReady.
//     Otherwise: set Ready=False, Reason=DeploymentDegraded.
//  3. Set website.Status.ReadyReplicas = deploy.Status.ReadyReplicas.
//  4. Set website.Status.ObservedGeneration = website.Generation.
//  5. Use apimeta.SetStatusCondition to set the condition (handles LastTransitionTime correctly).
//  6. Use r.Status().Update(ctx, website) to persist.
//
// Import apimeta "k8s.io/apimachinery/pkg/api/meta" for SetStatusCondition.
func (r *WebsiteReconciler) updateStatus(ctx context.Context, website *Website) error {
	// TODO: implement
	return nil
}
GOEOF

cat > "$WORK/reconciler_test.go" << 'GOEOF'
package websitestatus

import (
	"context"
	"testing"

	appsv1 "k8s.io/api/apps/v1"
	metav1 "k8s.io/apimachinery/pkg/apis/meta/v1"
	"k8s.io/apimachinery/pkg/types"
	ctrl "sigs.k8s.io/controller-runtime"
	"sigs.k8s.io/controller-runtime/pkg/client"
	"sigs.k8s.io/controller-runtime/pkg/client/fake"
)

func ptr32(v int32) *int32 { return &v }

func TestReconcile_StatusUpdated(t *testing.T) {
	scheme := NewScheme()
	c := fake.NewClientBuilder().WithScheme(scheme).Build()
	ctx := context.Background()

	w := &Website{
		TypeMeta:   metav1.TypeMeta{APIVersion: SchemeGroupVersion.String(), Kind: "Website"},
		ObjectMeta: metav1.ObjectMeta{Name: "status-test", Namespace: "dojo-operators", UID: "uid-s1", Generation: 1},
		Spec:       WebsiteSpec{Replicas: 2, URL: "https://example.com"},
	}
	if err := c.Create(ctx, w); err != nil {
		t.Fatalf("create: %v", err)
	}

	// Pre-create a Deployment with 2 ready replicas
	deploy := &appsv1.Deployment{
		ObjectMeta: metav1.ObjectMeta{Name: "status-test", Namespace: "dojo-operators"},
		Spec:       appsv1.DeploymentSpec{Replicas: ptr32(2)},
		Status:     appsv1.DeploymentStatus{ReadyReplicas: 2},
	}
	if err := c.Create(ctx, deploy); err != nil {
		t.Fatalf("create deploy: %v", err)
	}
	// Set Status separately (fake client Status subresource)
	if err := c.Status().Update(ctx, deploy); err != nil {
		// If fake client doesn't support Status subresource for Deployment, patch
		patch := client.MergeFrom(deploy.DeepCopy())
		deploy.Status.ReadyReplicas = 2
		_ = c.Patch(ctx, deploy, patch)
	}

	r := &WebsiteReconciler{Client: c, Scheme: scheme}
	if _, err := r.Reconcile(ctx, ctrl.Request{
		NamespacedName: types.NamespacedName{Name: "status-test", Namespace: "dojo-operators"},
	}); err != nil {
		t.Fatalf("Reconcile: %v", err)
	}

	updated := &Website{}
	if err := c.Get(ctx, types.NamespacedName{Name: "status-test", Namespace: "dojo-operators"}, updated); err != nil {
		t.Fatalf("get updated website: %v", err)
	}
	if updated.Status.ObservedGeneration != 1 {
		t.Errorf("observedGeneration = %d, want 1", updated.Status.ObservedGeneration)
	}
}
GOEOF

echo ""
echo "Work directory : $WORK"
echo ""
echo "Task: Implement updateStatus in reconciler.go"
echo "      Import: apimeta \"k8s.io/apimachinery/pkg/api/meta\""
echo "      Use: apimeta.SetStatusCondition(&website.Status.Conditions, metav1.Condition{...})"
echo ""
echo "cd $WORK && go mod tidy && go test ./..."
echo "bash courses/course-50-k8s-operators/challenges/05-status-conditions/verify.sh"
