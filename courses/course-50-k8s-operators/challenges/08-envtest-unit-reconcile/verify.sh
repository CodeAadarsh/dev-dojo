#!/usr/bin/env bash
# verify.sh for 08-envtest-unit-reconcile
# Sets KUBEBUILDER_ASSETS, ships hidden tests, runs go test ./..., prints flag.
set -uo pipefail

SLUG="08-envtest-unit-reconcile"
WORK="$HOME/.kube-dojo-work/course-50/$SLUG"
FLAG='KUBE{envtest_runs_a_real_apiserver}'

fail() { echo "FAIL: $1"; exit 1; }

[ -d "$WORK" ] \
    || fail "work directory missing — run setup.sh first"
[ -f "$WORK/reconciler_envtest_test.go" ] \
    || fail "reconciler_envtest_test.go missing — run setup.sh first"
[ -f "$WORK/suite_test.go" ] \
    || fail "suite_test.go missing — run setup.sh first"

command -v go >/dev/null 2>&1 \
    || fail "go not found in PATH — install Go 1.22+ from https://go.dev/dl/"

# ── locate or install setup-envtest ──────────────────────────────────────────
_SETUP_ENVTEST=$(command -v setup-envtest 2>/dev/null || echo "")
if [ -z "$_SETUP_ENVTEST" ]; then
  _GOBIN=$(go env GOPATH)/bin
  if [ -x "$_GOBIN/setup-envtest" ]; then
    _SETUP_ENVTEST="$_GOBIN/setup-envtest"
  else
    echo "setup-envtest not found — installing (requires network)..."
    go install sigs.k8s.io/controller-runtime/tools/setup-envtest@latest \
        || fail "go install setup-envtest failed — check network access"
    _SETUP_ENVTEST="$_GOBIN/setup-envtest"
  fi
fi

# ── set KUBEBUILDER_ASSETS ────────────────────────────────────────────────────
KUBEBUILDER_ASSETS=$("$_SETUP_ENVTEST" use 1.29 -p path 2>/dev/null) \
    || fail "setup-envtest failed — run: $_SETUP_ENVTEST use 1.29 to diagnose"
export KUBEBUILDER_ASSETS
echo "KUBEBUILDER_ASSETS=$KUBEBUILDER_ASSETS"

# ── ship hidden tests ─────────────────────────────────────────────────────────
cat > "$WORK/reconciler_hidden_test.go" << 'GOEOF'
package websiteenvtest

import (
	"context"
	"testing"
	"time"

	appsv1 "k8s.io/api/apps/v1"
	corev1 "k8s.io/api/core/v1"
	metav1 "k8s.io/apimachinery/pkg/apis/meta/v1"
	"k8s.io/apimachinery/pkg/types"
)

func TestHidden_ServiceCreatedViaEnvtest(t *testing.T) {
	ns := &corev1.Namespace{ObjectMeta: metav1.ObjectMeta{Name: "dojo-hidden-svc"}}
	if err := testClient.Create(testCtx, ns); err != nil {
		t.Fatalf("create namespace: %v", err)
	}
	t.Cleanup(func() { testClient.Delete(context.Background(), ns) })

	website := &Website{
		TypeMeta: metav1.TypeMeta{
			APIVersion: SchemeGroupVersion.String(),
			Kind:       "Website",
		},
		ObjectMeta: metav1.ObjectMeta{Name: "h-svc-site", Namespace: "dojo-hidden-svc"},
		Spec:       WebsiteSpec{Replicas: 1, URL: "https://hidden.example.com"},
	}
	if err := testClient.Create(testCtx, website); err != nil {
		t.Fatalf("create website: %v", err)
	}

	svc := &corev1.Service{}
	eventually(t, func() bool {
		err := testClient.Get(testCtx, types.NamespacedName{
			Name: "h-svc-site", Namespace: "dojo-hidden-svc",
		}, svc)
		return err == nil
	}, 10*time.Second, 100*time.Millisecond,
		"Service should be created by the reconciler")

	if len(svc.Spec.Ports) == 0 || svc.Spec.Ports[0].Port != 80 {
		t.Errorf("want Service port 80, got %v", svc.Spec.Ports)
	}
}

func TestHidden_OwnerReferenceViaEnvtest(t *testing.T) {
	ns := &corev1.Namespace{ObjectMeta: metav1.ObjectMeta{Name: "dojo-hidden-oref"}}
	if err := testClient.Create(testCtx, ns); err != nil {
		t.Fatalf("create namespace: %v", err)
	}
	t.Cleanup(func() { testClient.Delete(context.Background(), ns) })

	website := &Website{
		TypeMeta: metav1.TypeMeta{
			APIVersion: SchemeGroupVersion.String(),
			Kind:       "Website",
		},
		ObjectMeta: metav1.ObjectMeta{Name: "h-oref-site", Namespace: "dojo-hidden-oref"},
		Spec:       WebsiteSpec{Replicas: 2, URL: "https://hidden.example.com"},
	}
	if err := testClient.Create(testCtx, website); err != nil {
		t.Fatalf("create website: %v", err)
	}

	deploy := &appsv1.Deployment{}
	eventually(t, func() bool {
		err := testClient.Get(testCtx, types.NamespacedName{
			Name: "h-oref-site", Namespace: "dojo-hidden-oref",
		}, deploy)
		return err == nil
	}, 10*time.Second, 100*time.Millisecond,
		"Deployment should be created by the reconciler")

	if len(deploy.OwnerReferences) == 0 {
		t.Fatal("Deployment has no ownerReferences — SetControllerReference was not called")
	}
	if deploy.OwnerReferences[0].Name != "h-oref-site" {
		t.Errorf("ownerReference.Name = %q, want %q",
			deploy.OwnerReferences[0].Name, "h-oref-site")
	}
	if deploy.OwnerReferences[0].Controller == nil || !*deploy.OwnerReferences[0].Controller {
		t.Error("ownerReference.controller should be true")
	}
}

func TestHidden_ReplicaScaleViaEnvtest(t *testing.T) {
	ns := &corev1.Namespace{ObjectMeta: metav1.ObjectMeta{Name: "dojo-hidden-scale"}}
	if err := testClient.Create(testCtx, ns); err != nil {
		t.Fatalf("create namespace: %v", err)
	}
	t.Cleanup(func() { testClient.Delete(context.Background(), ns) })

	website := &Website{
		TypeMeta: metav1.TypeMeta{
			APIVersion: SchemeGroupVersion.String(),
			Kind:       "Website",
		},
		ObjectMeta: metav1.ObjectMeta{Name: "h-scale-site", Namespace: "dojo-hidden-scale"},
		Spec:       WebsiteSpec{Replicas: 3, URL: "https://hidden.example.com"},
	}
	if err := testClient.Create(testCtx, website); err != nil {
		t.Fatalf("create website: %v", err)
	}

	deploy := &appsv1.Deployment{}
	eventually(t, func() bool {
		err := testClient.Get(testCtx, types.NamespacedName{
			Name: "h-scale-site", Namespace: "dojo-hidden-scale",
		}, deploy)
		return err == nil && deploy.Spec.Replicas != nil && *deploy.Spec.Replicas == 3
	}, 10*time.Second, 100*time.Millisecond,
		"Deployment should have 3 replicas matching Website.spec.replicas")

	if deploy.Spec.Replicas == nil || *deploy.Spec.Replicas != 3 {
		t.Errorf("want 3 replicas, got %v", deploy.Spec.Replicas)
	}
}
GOEOF

cd "$WORK"
echo ""
echo "Running go test ./... (envtest starts kube-apiserver + etcd — takes a few seconds)..."
echo ""
if go test ./... 2>&1; then
  echo ""
  echo "All envtest tests passed. Submit this flag in the platform:"
  echo ""
  echo "    $FLAG"
else
  fail "tests failed — ensure TestReconcile_EnvtestDeploymentCreated is fully implemented (see brief.md)"
fi
