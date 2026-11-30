#!/usr/bin/env bash
# verify.sh for 02-first-reconciler
# Ships hidden tests, runs go test ./..., prints flag on full pass.
set -uo pipefail

SLUG="02-first-reconciler"
WORK="$HOME/.kube-dojo-work/course-50/$SLUG"
FLAG='KUBE{reconciler_owns_the_deployment}'

fail() { echo "FAIL: $1"; exit 1; }

[ -d "$WORK" ]             || fail "work directory missing — run setup.sh first"
[ -f "$WORK/go.mod" ]      || fail "go.mod missing — run setup.sh first"
[ -f "$WORK/reconciler.go" ] || fail "reconciler.go missing — run setup.sh first"

command -v go >/dev/null 2>&1 || fail "go not found in PATH"

# ── Ship hidden tests ─────────────────────────────────────────────────────────
cat > "$WORK/reconciler_hidden_test.go" << 'GOEOF'
package websitereconciler

import (
	"context"
	"testing"

	appsv1 "k8s.io/api/apps/v1"
	corev1 "k8s.io/api/core/v1"
	metav1 "k8s.io/apimachinery/pkg/apis/meta/v1"
	"k8s.io/apimachinery/pkg/types"
	ctrl "sigs.k8s.io/controller-runtime"
	"sigs.k8s.io/controller-runtime/pkg/client/fake"
)

func newTestWebsite(name, ns string, replicas int32) *Website {
	return &Website{
		TypeMeta: metav1.TypeMeta{
			APIVersion: SchemeGroupVersion.String(),
			Kind:       "Website",
		},
		ObjectMeta: metav1.ObjectMeta{
			Name:      name,
			Namespace: ns,
			UID:       types.UID("uid-" + name),
		},
		Spec: WebsiteSpec{Replicas: replicas, URL: "https://example.com"},
	}
}

func TestHidden_ServiceCreated(t *testing.T) {
	scheme := NewScheme()
	c := fake.NewClientBuilder().WithScheme(scheme).Build()
	ctx := context.Background()
	w := newTestWebsite("svc-site", "dojo-operators", 1)
	if err := c.Create(ctx, w); err != nil {
		t.Fatalf("create website: %v", err)
	}
	r := &WebsiteReconciler{Client: c, Scheme: scheme}
	if _, err := r.Reconcile(ctx, ctrl.Request{
		NamespacedName: types.NamespacedName{Name: "svc-site", Namespace: "dojo-operators"},
	}); err != nil {
		t.Fatalf("Reconcile error: %v", err)
	}
	svc := &corev1.Service{}
	if err := c.Get(ctx, types.NamespacedName{Name: "svc-site", Namespace: "dojo-operators"}, svc); err != nil {
		t.Fatalf("Service not found after Reconcile: %v", err)
	}
	if len(svc.Spec.Ports) == 0 || svc.Spec.Ports[0].Port != 80 {
		t.Errorf("expected Service port 80, got %v", svc.Spec.Ports)
	}
}

func TestHidden_OwnerReference(t *testing.T) {
	scheme := NewScheme()
	c := fake.NewClientBuilder().WithScheme(scheme).Build()
	ctx := context.Background()
	w := newTestWebsite("owned-site", "dojo-operators", 2)
	if err := c.Create(ctx, w); err != nil {
		t.Fatalf("create website: %v", err)
	}
	r := &WebsiteReconciler{Client: c, Scheme: scheme}
	if _, err := r.Reconcile(ctx, ctrl.Request{
		NamespacedName: types.NamespacedName{Name: "owned-site", Namespace: "dojo-operators"},
	}); err != nil {
		t.Fatalf("Reconcile error: %v", err)
	}
	deploy := &appsv1.Deployment{}
	if err := c.Get(ctx, types.NamespacedName{Name: "owned-site", Namespace: "dojo-operators"}, deploy); err != nil {
		t.Fatalf("Deployment not found: %v", err)
	}
	if len(deploy.OwnerReferences) == 0 {
		t.Fatal("Deployment has no ownerReferences — SetControllerReference was not called")
	}
	if deploy.OwnerReferences[0].Name != "owned-site" {
		t.Errorf("ownerReference.Name = %q, want %q", deploy.OwnerReferences[0].Name, "owned-site")
	}
}

func TestHidden_Idempotent(t *testing.T) {
	scheme := NewScheme()
	c := fake.NewClientBuilder().WithScheme(scheme).Build()
	ctx := context.Background()
	w := newTestWebsite("idem-site", "dojo-operators", 3)
	if err := c.Create(ctx, w); err != nil {
		t.Fatalf("create website: %v", err)
	}
	r := &WebsiteReconciler{Client: c, Scheme: scheme}
	req := ctrl.Request{NamespacedName: types.NamespacedName{Name: "idem-site", Namespace: "dojo-operators"}}
	if _, err := r.Reconcile(ctx, req); err != nil {
		t.Fatalf("first Reconcile error: %v", err)
	}
	if _, err := r.Reconcile(ctx, req); err != nil {
		t.Fatalf("second Reconcile error (idempotency): %v", err)
	}
	deploy := &appsv1.Deployment{}
	if err := c.Get(ctx, types.NamespacedName{Name: "idem-site", Namespace: "dojo-operators"}, deploy); err != nil {
		t.Fatalf("Deployment not found after two reconciles: %v", err)
	}
	if deploy.Spec.Replicas == nil || *deploy.Spec.Replicas != 3 {
		t.Errorf("after idempotent reconcile, want 3 replicas, got %v", deploy.Spec.Replicas)
	}
}

func TestHidden_UpdatesReplicas(t *testing.T) {
	scheme := NewScheme()
	c := fake.NewClientBuilder().WithScheme(scheme).Build()
	ctx := context.Background()
	w := newTestWebsite("scale-site", "dojo-operators", 1)
	if err := c.Create(ctx, w); err != nil {
		t.Fatalf("create website: %v", err)
	}
	r := &WebsiteReconciler{Client: c, Scheme: scheme}
	req := ctrl.Request{NamespacedName: types.NamespacedName{Name: "scale-site", Namespace: "dojo-operators"}}
	if _, err := r.Reconcile(ctx, req); err != nil {
		t.Fatalf("first Reconcile: %v", err)
	}
	// Update website replicas to 5
	fresh := &Website{}
	if err := c.Get(ctx, req.NamespacedName, fresh); err != nil {
		t.Fatalf("re-fetch website: %v", err)
	}
	fresh.Spec.Replicas = 5
	if err := c.Update(ctx, fresh); err != nil {
		t.Fatalf("update website replicas: %v", err)
	}
	if _, err := r.Reconcile(ctx, req); err != nil {
		t.Fatalf("second Reconcile: %v", err)
	}
	deploy := &appsv1.Deployment{}
	if err := c.Get(ctx, types.NamespacedName{Name: "scale-site", Namespace: "dojo-operators"}, deploy); err != nil {
		t.Fatalf("Deployment not found: %v", err)
	}
	if deploy.Spec.Replicas == nil || *deploy.Spec.Replicas != 5 {
		t.Errorf("after replica update, want 5 replicas, got %v", deploy.Spec.Replicas)
	}
}
GOEOF

cd "$WORK"
echo "Running go test ./... (visible + hidden tests)..."
echo ""
if go test ./... 2>&1; then
  echo ""
  echo "All tests passed. Submit this flag in the platform:"
  echo ""
  echo "    $FLAG"
else
  fail "test suite has failures — fix your Reconcile implementation and retry"
fi
