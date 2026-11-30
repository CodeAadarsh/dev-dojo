#!/usr/bin/env bash
# setup.sh for 04-finalizer-cleanup
set -euo pipefail

SLUG="04-finalizer-cleanup"
WORK="$HOME/.kube-dojo-work/course-50/$SLUG"
mkdir -p "$WORK"

ctx=$(kubectl config current-context 2>/dev/null || echo "none")
if [ "$ctx" != "kind-dojo" ]; then
  echo "NOTE: current context is '$ctx'. This challenge uses go test (no cluster required)."
fi

cat > "$WORK/go.mod" << 'EOF'
module github.com/dojo/website-finalizer

go 1.22

require (
	k8s.io/api v0.29.3
	k8s.io/apimachinery v0.29.3
	sigs.k8s.io/controller-runtime v0.17.3
)
EOF

cat > "$WORK/website_types.go" << 'GOEOF'
package websitefinalizer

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
package websitefinalizer

import (
	"context"
	"fmt"

	corev1 "k8s.io/api/core/v1"
	apierrors "k8s.io/apimachinery/pkg/api/errors"
	metav1 "k8s.io/apimachinery/pkg/apis/meta/v1"
	"k8s.io/apimachinery/pkg/runtime"
	"k8s.io/apimachinery/pkg/types"
	ctrl "sigs.k8s.io/controller-runtime"
	"sigs.k8s.io/controller-runtime/pkg/client"
	"sigs.k8s.io/controller-runtime/pkg/controller/controllerutil"
)

// WebsiteFinalizer is the finalizer string added to Website objects.
// It signals that this controller must clean up an external ConfigMap "registry"
// before the Website can be deleted.
const WebsiteFinalizer = "dojo.io/dns-cleanup"

// RegistryNamespace is where the registry ConfigMaps live.
const RegistryNamespace = "dojo-operators"

type WebsiteReconciler struct {
	client.Client
	Scheme *runtime.Scheme
}

// Reconcile implements the full finalizer lifecycle:
//
//  1. If Website not found, return nil.
//  2. If DeletionTimestamp is set, run handleDeletion.
//  3. If finalizer absent, add it.
//  4. Otherwise, ensure a registry ConfigMap "website-{name}-registry" exists
//     (simulates registering in an external DNS system).
func (r *WebsiteReconciler) Reconcile(ctx context.Context, req ctrl.Request) (ctrl.Result, error) {
	var website Website
	if err := r.Get(ctx, req.NamespacedName, &website); err != nil {
		return ctrl.Result{}, client.IgnoreNotFound(err)
	}

	// TODO: Check DeletionTimestamp BEFORE adding the finalizer.
	// If !website.DeletionTimestamp.IsZero() → call r.handleDeletion(ctx, &website)

	// TODO: Add finalizer if absent.
	// Use controllerutil.ContainsFinalizer and controllerutil.AddFinalizer.

	// Ensure the registry ConfigMap exists (simulates DNS registration).
	return ctrl.Result{}, r.ensureRegistry(ctx, &website)
}

// handleDeletion runs cleanup and removes the finalizer.
//
// Rules:
//  1. If the finalizer is not present, return nil (already cleaned up).
//  2. Call cleanupRegistry (must be idempotent — tolerates "not found").
//  3. Only after cleanup succeeds: call controllerutil.RemoveFinalizer + r.Update.
func (r *WebsiteReconciler) handleDeletion(ctx context.Context, website *Website) (ctrl.Result, error) {
	panic("implement me")
}

// ensureRegistry creates the registry ConfigMap "website-{name}-registry" in RegistryNamespace.
// This simulates registering a website in an external DNS system.
func (r *WebsiteReconciler) ensureRegistry(ctx context.Context, website *Website) error {
	name := fmt.Sprintf("website-%s-registry", website.Name)
	cm := &corev1.ConfigMap{
		ObjectMeta: metav1.ObjectMeta{Name: name, Namespace: RegistryNamespace},
		Data:       map[string]string{"url": website.Spec.URL},
	}
	err := r.Create(ctx, cm)
	if apierrors.IsAlreadyExists(err) {
		return nil
	}
	return err
}

// cleanupRegistry deletes the registry ConfigMap for the given website.
// MUST be idempotent: if the ConfigMap does not exist, return nil (not an error).
func (r *WebsiteReconciler) cleanupRegistry(ctx context.Context, website *Website) error {
	name := fmt.Sprintf("website-%s-registry", website.Name)
	cm := &corev1.ConfigMap{}
	err := r.Get(ctx, types.NamespacedName{Name: name, Namespace: RegistryNamespace}, cm)
	if apierrors.IsNotFound(err) {
		// Already gone — idempotent success.
		return nil
	}
	if err != nil {
		return fmt.Errorf("get registry configmap: %w", err)
	}
	return r.Delete(ctx, cm)
}

// addFinalizer is a helper used in tests to verify the pattern.
func addFinalizer(website *Website) bool {
	if controllerutil.ContainsFinalizer(website, WebsiteFinalizer) {
		return false
	}
	controllerutil.AddFinalizer(website, WebsiteFinalizer)
	return true
}
GOEOF

cat > "$WORK/reconciler_test.go" << 'GOEOF'
package websitefinalizer

import (
	"context"
	"testing"

	metav1 "k8s.io/apimachinery/pkg/apis/meta/v1"
	"k8s.io/apimachinery/pkg/types"
	ctrl "sigs.k8s.io/controller-runtime"
	"sigs.k8s.io/controller-runtime/pkg/client/fake"
)

func TestReconcile_AddsFinalizer(t *testing.T) {
	scheme := NewScheme()
	c := fake.NewClientBuilder().WithScheme(scheme).Build()
	ctx := context.Background()

	w := &Website{
		TypeMeta:   metav1.TypeMeta{APIVersion: SchemeGroupVersion.String(), Kind: "Website"},
		ObjectMeta: metav1.ObjectMeta{Name: "fin-test", Namespace: "dojo-operators", UID: "uid-fin"},
		Spec:       WebsiteSpec{Replicas: 1, URL: "https://example.com"},
	}
	if err := c.Create(ctx, w); err != nil {
		t.Fatalf("create: %v", err)
	}

	r := &WebsiteReconciler{Client: c, Scheme: scheme}
	if _, err := r.Reconcile(ctx, ctrl.Request{
		NamespacedName: types.NamespacedName{Name: "fin-test", Namespace: "dojo-operators"},
	}); err != nil {
		t.Fatalf("Reconcile: %v", err)
	}

	updated := &Website{}
	if err := c.Get(ctx, types.NamespacedName{Name: "fin-test", Namespace: "dojo-operators"}, updated); err != nil {
		t.Fatalf("get: %v", err)
	}
	found := false
	for _, f := range updated.Finalizers {
		if f == WebsiteFinalizer {
			found = true
		}
	}
	if !found {
		t.Errorf("finalizer %q not found in %v", WebsiteFinalizer, updated.Finalizers)
	}
}
GOEOF

echo ""
echo "Work directory : $WORK"
echo ""
echo "Task: Implement Reconcile (DeletionTimestamp check + finalizer add) and handleDeletion."
echo ""
echo "cd $WORK && go mod tidy && go test ./..."
echo "bash courses/course-50-k8s-operators/challenges/04-finalizer-cleanup/verify.sh"
