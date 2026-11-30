#!/usr/bin/env bash
# verify.sh for 04-finalizer-cleanup
set -uo pipefail

SLUG="04-finalizer-cleanup"
WORK="$HOME/.kube-dojo-work/course-50/$SLUG"
FLAG='KUBE{remove_finalizer_last}'

fail() { echo "FAIL: $1"; exit 1; }

[ -d "$WORK" ]             || fail "work directory missing — run setup.sh first"
[ -f "$WORK/reconciler.go" ] || fail "reconciler.go missing — run setup.sh first"
command -v go >/dev/null 2>&1 || fail "go not found in PATH"

cat > "$WORK/finalizer_hidden_test.go" << 'GOEOF'
package websitefinalizer

import (
	"context"
	"fmt"
	"testing"
	"time"

	corev1 "k8s.io/api/core/v1"
	metav1 "k8s.io/apimachinery/pkg/apis/meta/v1"
	"k8s.io/apimachinery/pkg/types"
	ctrl "sigs.k8s.io/controller-runtime"
	"sigs.k8s.io/controller-runtime/pkg/client"
	"sigs.k8s.io/controller-runtime/pkg/client/fake"
	"sigs.k8s.io/controller-runtime/pkg/controller/controllerutil"
)

func makeWebsite(name string) *Website {
	return &Website{
		TypeMeta: metav1.TypeMeta{
			APIVersion: SchemeGroupVersion.String(),
			Kind:       "Website",
		},
		ObjectMeta: metav1.ObjectMeta{
			Name:      name,
			Namespace: "dojo-operators",
			UID:       types.UID("uid-" + name),
		},
		Spec: WebsiteSpec{Replicas: 1, URL: "https://example.com"},
	}
}

func TestHidden_RegistryCreatedOnReconcile(t *testing.T) {
	scheme := NewScheme()
	c := fake.NewClientBuilder().WithScheme(scheme).Build()
	ctx := context.Background()

	w := makeWebsite("reg-test")
	if err := c.Create(ctx, w); err != nil {
		t.Fatalf("create website: %v", err)
	}

	r := &WebsiteReconciler{Client: c, Scheme: scheme}
	req := ctrl.Request{NamespacedName: types.NamespacedName{Name: "reg-test", Namespace: "dojo-operators"}}

	// First reconcile adds finalizer and returns
	if _, err := r.Reconcile(ctx, req); err != nil {
		t.Fatalf("first reconcile: %v", err)
	}
	// Second reconcile (now with finalizer) creates registry
	if _, err := r.Reconcile(ctx, req); err != nil {
		t.Fatalf("second reconcile: %v", err)
	}

	cmName := fmt.Sprintf("website-%s-registry", "reg-test")
	cm := &corev1.ConfigMap{}
	if err := c.Get(ctx, types.NamespacedName{Name: cmName, Namespace: "dojo-operators"}, cm); err != nil {
		t.Fatalf("registry ConfigMap not found after reconcile: %v", err)
	}
}

func TestHidden_CleanupOnDeletion(t *testing.T) {
	scheme := NewScheme()
	c := fake.NewClientBuilder().WithScheme(scheme).Build()
	ctx := context.Background()

	w := makeWebsite("del-test")
	// Pre-add the finalizer so we can test deletion directly
	controllerutil.AddFinalizer(w, WebsiteFinalizer)
	if err := c.Create(ctx, w); err != nil {
		t.Fatalf("create website: %v", err)
	}

	// Pre-create the registry ConfigMap (simulates it having been created on a previous reconcile)
	regCM := &corev1.ConfigMap{
		ObjectMeta: metav1.ObjectMeta{
			Name:      fmt.Sprintf("website-%s-registry", "del-test"),
			Namespace: "dojo-operators",
		},
		Data: map[string]string{"url": "https://example.com"},
	}
	if err := c.Create(ctx, regCM); err != nil {
		t.Fatalf("create registry configmap: %v", err)
	}

	// Simulate deletion: set DeletionTimestamp on the Website
	now := metav1.NewTime(time.Now())
	fresh := &Website{}
	if err := c.Get(ctx, types.NamespacedName{Name: "del-test", Namespace: "dojo-operators"}, fresh); err != nil {
		t.Fatalf("get website: %v", err)
	}
	patch := client.MergeFrom(fresh.DeepCopy())
	fresh.DeletionTimestamp = &now
	if err := c.Patch(ctx, fresh, patch); err != nil {
		t.Fatalf("set DeletionTimestamp: %v", err)
	}

	r := &WebsiteReconciler{Client: c, Scheme: scheme}
	req := ctrl.Request{NamespacedName: types.NamespacedName{Name: "del-test", Namespace: "dojo-operators"}}

	if _, err := r.Reconcile(ctx, req); err != nil {
		t.Fatalf("deletion reconcile: %v", err)
	}

	// Registry ConfigMap must be gone
	cmName := fmt.Sprintf("website-%s-registry", "del-test")
	cmGone := &corev1.ConfigMap{}
	getErr := c.Get(ctx, types.NamespacedName{Name: cmName, Namespace: "dojo-operators"}, cmGone)
	if getErr == nil {
		t.Error("registry ConfigMap still exists after deletion reconcile — cleanupRegistry not called or failed silently")
	}

	// Finalizer must be removed
	afterDel := &Website{}
	if err := c.Get(ctx, types.NamespacedName{Name: "del-test", Namespace: "dojo-operators"}, afterDel); err != nil {
		t.Fatalf("get website after deletion reconcile: %v", err)
	}
	if controllerutil.ContainsFinalizer(afterDel, WebsiteFinalizer) {
		t.Errorf("finalizer %q still present after cleanup — RemoveFinalizer not called", WebsiteFinalizer)
	}
}

func TestHidden_CleanupIdempotent(t *testing.T) {
	scheme := NewScheme()
	c := fake.NewClientBuilder().WithScheme(scheme).Build()
	ctx := context.Background()

	w := makeWebsite("idem-del")
	controllerutil.AddFinalizer(w, WebsiteFinalizer)
	if err := c.Create(ctx, w); err != nil {
		t.Fatalf("create: %v", err)
	}

	// Simulate deletion WITHOUT pre-creating the registry (it was never created or already gone)
	now := metav1.NewTime(time.Now())
	patch := client.MergeFrom(w.DeepCopy())
	w.DeletionTimestamp = &now
	if err := c.Patch(ctx, w, patch); err != nil {
		t.Fatalf("set DeletionTimestamp: %v", err)
	}

	r := &WebsiteReconciler{Client: c, Scheme: scheme}
	req := ctrl.Request{NamespacedName: types.NamespacedName{Name: "idem-del", Namespace: "dojo-operators"}}

	// First deletion reconcile (registry not found — cleanupRegistry must not error)
	if _, err := r.Reconcile(ctx, req); err != nil {
		t.Fatalf("first deletion reconcile (no registry): %v — cleanupRegistry is not idempotent", err)
	}
	// Second deletion reconcile (finalizer already removed — must be a no-op)
	if _, err := r.Reconcile(ctx, req); err != nil {
		t.Fatalf("second deletion reconcile: %v", err)
	}
}
GOEOF

cd "$WORK"
echo "Running go test ./... ..."
echo ""
if go test ./... 2>&1; then
  echo ""
  echo "All tests passed. Submit this flag in the platform:"
  echo ""
  echo "    $FLAG"
else
  fail "tests failed — implement Reconcile (DeletionTimestamp check + finalizer add) and handleDeletion"
fi
