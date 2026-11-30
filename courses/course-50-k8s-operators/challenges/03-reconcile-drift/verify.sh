#!/usr/bin/env bash
# verify.sh for 03-reconcile-drift
set -uo pipefail

SLUG="03-reconcile-drift"
WORK="$HOME/.kube-dojo-work/course-50/$SLUG"
FLAG='KUBE{level_triggered_self_heals}'

fail() { echo "FAIL: $1"; exit 1; }

[ -d "$WORK" ]             || fail "work directory missing — run setup.sh first"
[ -f "$WORK/reconciler.go" ] || fail "reconciler.go missing — run setup.sh first"
command -v go >/dev/null 2>&1 || fail "go not found in PATH"

cat > "$WORK/drift_hidden_test.go" << 'GOEOF'
package websitedrift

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

func TestHidden_SelfHealsDrift(t *testing.T) {
	scheme := NewScheme()
	c := fake.NewClientBuilder().WithScheme(scheme).Build()
	ctx := context.Background()

	w := &Website{
		TypeMeta:   metav1.TypeMeta{APIVersion: SchemeGroupVersion.String(), Kind: "Website"},
		ObjectMeta: metav1.ObjectMeta{Name: "heal-test", Namespace: "dojo-operators", UID: "uid-heal"},
		Spec:       WebsiteSpec{Replicas: 3, URL: "https://example.com"},
	}
	if err := c.Create(ctx, w); err != nil {
		t.Fatalf("create website: %v", err)
	}

	r := &WebsiteReconciler{Client: c, Scheme: scheme}
	req := ctrl.Request{NamespacedName: types.NamespacedName{Name: "heal-test", Namespace: "dojo-operators"}}

	// First reconcile — creates Deployment with 3 replicas
	if _, err := r.Reconcile(ctx, req); err != nil {
		t.Fatalf("first Reconcile: %v", err)
	}

	// Simulate drift: someone manually sets replicas to 1
	deploy := &appsv1.Deployment{}
	if err := c.Get(ctx, types.NamespacedName{Name: "heal-test", Namespace: "dojo-operators"}, deploy); err != nil {
		t.Fatalf("get deployment: %v", err)
	}
	patch := client.MergeFrom(deploy.DeepCopy())
	deploy.Spec.Replicas = ptr32(1)
	if err := c.Patch(ctx, deploy, patch); err != nil {
		t.Fatalf("simulate drift: %v", err)
	}

	// Verify drift was introduced
	fresh := &appsv1.Deployment{}
	if err := c.Get(ctx, types.NamespacedName{Name: "heal-test", Namespace: "dojo-operators"}, fresh); err != nil {
		t.Fatalf("re-fetch: %v", err)
	}
	if fresh.Spec.Replicas == nil || *fresh.Spec.Replicas != 1 {
		t.Fatalf("drift setup failed: expected 1 replica, got %v", fresh.Spec.Replicas)
	}

	// Second reconcile — must heal the drift back to 3
	if _, err := r.Reconcile(ctx, req); err != nil {
		t.Fatalf("second Reconcile: %v", err)
	}

	healed := &appsv1.Deployment{}
	if err := c.Get(ctx, types.NamespacedName{Name: "heal-test", Namespace: "dojo-operators"}, healed); err != nil {
		t.Fatalf("get healed deployment: %v", err)
	}
	if healed.Spec.Replicas == nil || *healed.Spec.Replicas != 3 {
		t.Errorf("DRIFT NOT HEALED: want 3 replicas, got %v — reconciler is edge-triggered, not level-triggered", healed.Spec.Replicas)
	}
}

func TestHidden_IdempotentNoSideEffects(t *testing.T) {
	scheme := NewScheme()
	c := fake.NewClientBuilder().WithScheme(scheme).Build()
	ctx := context.Background()

	w := &Website{
		TypeMeta:   metav1.TypeMeta{APIVersion: SchemeGroupVersion.String(), Kind: "Website"},
		ObjectMeta: metav1.ObjectMeta{Name: "noop-test", Namespace: "dojo-operators", UID: "uid-noop"},
		Spec:       WebsiteSpec{Replicas: 2, URL: "https://example.com"},
	}
	if err := c.Create(ctx, w); err != nil {
		t.Fatalf("create: %v", err)
	}

	r := &WebsiteReconciler{Client: c, Scheme: scheme}
	req := ctrl.Request{NamespacedName: types.NamespacedName{Name: "noop-test", Namespace: "dojo-operators"}}

	for i := 0; i < 3; i++ {
		if _, err := r.Reconcile(ctx, req); err != nil {
			t.Fatalf("reconcile #%d: %v", i+1, err)
		}
	}

	deploy := &appsv1.Deployment{}
	if err := c.Get(ctx, types.NamespacedName{Name: "noop-test", Namespace: "dojo-operators"}, deploy); err != nil {
		t.Fatalf("get: %v", err)
	}
	if deploy.Spec.Replicas == nil || *deploy.Spec.Replicas != 2 {
		t.Errorf("after 3 reconciles, want 2 replicas, got %v", deploy.Spec.Replicas)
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
  fail "tests failed — make reconcileDeployment detect and fix replica drift"
fi
