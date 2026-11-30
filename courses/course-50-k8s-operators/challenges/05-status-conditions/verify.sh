#!/usr/bin/env bash
# verify.sh for 05-status-conditions
set -uo pipefail

SLUG="05-status-conditions"
WORK="$HOME/.kube-dojo-work/course-50/$SLUG"
FLAG='KUBE{observed_generation_tracks_convergence}'

fail() { echo "FAIL: $1"; exit 1; }

[ -d "$WORK" ]             || fail "work directory missing — run setup.sh first"
[ -f "$WORK/reconciler.go" ] || fail "reconciler.go missing — run setup.sh first"
command -v go >/dev/null 2>&1 || fail "go not found in PATH"

cat > "$WORK/status_hidden_test.go" << 'GOEOF'
package websitestatus

import (
	"context"
	"testing"

	appsv1 "k8s.io/api/apps/v1"
	apimeta "k8s.io/apimachinery/pkg/api/meta"
	metav1 "k8s.io/apimachinery/pkg/apis/meta/v1"
	"k8s.io/apimachinery/pkg/types"
	ctrl "sigs.k8s.io/controller-runtime"
	"sigs.k8s.io/controller-runtime/pkg/client/fake"
)

func p32(v int32) *int32 { return &v }

func TestHidden_ReadyConditionTrue(t *testing.T) {
	scheme := NewScheme()
	c := fake.NewClientBuilder().WithScheme(scheme).WithStatusSubresource(&Website{}).Build()
	ctx := context.Background()

	w := &Website{
		TypeMeta:   metav1.TypeMeta{APIVersion: SchemeGroupVersion.String(), Kind: "Website"},
		ObjectMeta: metav1.ObjectMeta{Name: "ready-test", Namespace: "dojo-operators", UID: "uid-r1", Generation: 2},
		Spec:       WebsiteSpec{Replicas: 1, URL: "https://example.com"},
	}
	if err := c.Create(ctx, w); err != nil {
		t.Fatalf("create website: %v", err)
	}

	deploy := &appsv1.Deployment{
		ObjectMeta: metav1.ObjectMeta{Name: "ready-test", Namespace: "dojo-operators"},
		Spec:       appsv1.DeploymentSpec{Replicas: p32(1), Selector: &metav1.LabelSelector{MatchLabels: map[string]string{"app": "ready-test"}}},
		Status:     appsv1.DeploymentStatus{ReadyReplicas: 1},
	}
	if err := c.Create(ctx, deploy); err != nil {
		t.Fatalf("create deploy: %v", err)
	}

	r := &WebsiteReconciler{Client: c, Scheme: scheme}
	if _, err := r.Reconcile(ctx, ctrl.Request{
		NamespacedName: types.NamespacedName{Name: "ready-test", Namespace: "dojo-operators"},
	}); err != nil {
		t.Fatalf("Reconcile: %v", err)
	}

	updated := &Website{}
	if err := c.Get(ctx, types.NamespacedName{Name: "ready-test", Namespace: "dojo-operators"}, updated); err != nil {
		t.Fatalf("get: %v", err)
	}

	if updated.Status.ObservedGeneration != 2 {
		t.Errorf("observedGeneration = %d, want 2", updated.Status.ObservedGeneration)
	}

	cond := apimeta.FindStatusCondition(updated.Status.Conditions, "Ready")
	if cond == nil {
		t.Fatal("Ready condition not set — updateStatus not calling SetStatusCondition")
	}
	if cond.Status != metav1.ConditionTrue {
		t.Errorf("Ready condition status = %q, want True (1 ready, 1 desired)", cond.Status)
	}
}

func TestHidden_ReadyConditionFalse(t *testing.T) {
	scheme := NewScheme()
	c := fake.NewClientBuilder().WithScheme(scheme).WithStatusSubresource(&Website{}).Build()
	ctx := context.Background()

	w := &Website{
		TypeMeta:   metav1.TypeMeta{APIVersion: SchemeGroupVersion.String(), Kind: "Website"},
		ObjectMeta: metav1.ObjectMeta{Name: "degraded-test", Namespace: "dojo-operators", UID: "uid-d1", Generation: 1},
		Spec:       WebsiteSpec{Replicas: 3, URL: "https://example.com"},
	}
	if err := c.Create(ctx, w); err != nil {
		t.Fatalf("create website: %v", err)
	}

	deploy := &appsv1.Deployment{
		ObjectMeta: metav1.ObjectMeta{Name: "degraded-test", Namespace: "dojo-operators"},
		Spec:       appsv1.DeploymentSpec{Replicas: p32(3), Selector: &metav1.LabelSelector{MatchLabels: map[string]string{"app": "degraded-test"}}},
		Status:     appsv1.DeploymentStatus{ReadyReplicas: 1},
	}
	if err := c.Create(ctx, deploy); err != nil {
		t.Fatalf("create deploy: %v", err)
	}

	r := &WebsiteReconciler{Client: c, Scheme: scheme}
	if _, err := r.Reconcile(ctx, ctrl.Request{
		NamespacedName: types.NamespacedName{Name: "degraded-test", Namespace: "dojo-operators"},
	}); err != nil {
		t.Fatalf("Reconcile: %v", err)
	}

	updated := &Website{}
	if err := c.Get(ctx, types.NamespacedName{Name: "degraded-test", Namespace: "dojo-operators"}, updated); err != nil {
		t.Fatalf("get: %v", err)
	}

	cond := apimeta.FindStatusCondition(updated.Status.Conditions, "Ready")
	if cond == nil {
		t.Fatal("Ready condition not set")
	}
	if cond.Status != metav1.ConditionFalse {
		t.Errorf("Ready condition = %q, want False (1/3 replicas ready)", cond.Status)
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
  fail "tests failed — implement updateStatus with conditions and observedGeneration"
fi
