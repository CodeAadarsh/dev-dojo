#!/usr/bin/env bash
# setup.sh for 08-envtest-unit-reconcile
# Scaffolds a kubebuilder-style Go project with a working reconciler and an
# envtest test skeleton.  Run from the kube-dojo workspace root.
# Idempotent — re-running overwrites all generated source files.
set -euo pipefail

SLUG="08-envtest-unit-reconcile"
WORK="$HOME/.kube-dojo-work/course-50/$SLUG"
mkdir -p "$WORK/config/crd/bases"

ctx=$(kubectl config current-context 2>/dev/null || echo "none")
if [ "$ctx" != "kind-dojo" ]; then
  echo "NOTE: current context is '$ctx'. This challenge uses envtest (no live cluster needed)."
fi

if ! command -v go >/dev/null 2>&1; then
  echo "ERROR: 'go' not found in PATH."
  echo "       Install Go 1.22+ from https://go.dev/dl/ then re-run setup.sh."
  exit 1
fi

# ── go.mod ────────────────────────────────────────────────────────────────────
cat > "$WORK/go.mod" << 'EOF'
module github.com/dojo/website-envtest

go 1.22

require (
	k8s.io/api v0.29.3
	k8s.io/apimachinery v0.29.3
	sigs.k8s.io/controller-runtime v0.17.3
)
EOF

# ── CRD YAML — loaded by envtest.Environment at startup ───────────────────────
cat > "$WORK/config/crd/bases/dojo.io_websites.yaml" << 'EOF'
apiVersion: apiextensions.k8s.io/v1
kind: CustomResourceDefinition
metadata:
  name: websites.dojo.io
spec:
  group: dojo.io
  names:
    kind: Website
    listKind: WebsiteList
    plural: websites
    singular: website
  scope: Namespaced
  versions:
  - name: v1
    schema:
      openAPIV3Schema:
        properties:
          apiVersion:
            type: string
          kind:
            type: string
          metadata:
            type: object
          spec:
            properties:
              replicas:
                format: int32
                minimum: 1
                type: integer
              url:
                type: string
            required:
            - replicas
            - url
            type: object
          status:
            properties:
              readyReplicas:
                format: int32
                type: integer
            type: object
        type: object
    served: true
    storage: true
EOF

# ── website_types.go — provided, do not modify ────────────────────────────────
cat > "$WORK/website_types.go" << 'GOEOF'
package websiteenvtest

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
func NewScheme() *runtime.Scheme {
	s := runtime.NewScheme()
	_ = appsv1.AddToScheme(s)
	_ = corev1.AddToScheme(s)
	s.AddKnownTypes(SchemeGroupVersion, &Website{}, &WebsiteList{})
	metav1.AddToGroupVersion(s, SchemeGroupVersion)
	return s
}
GOEOF

# ── reconciler.go — complete, working implementation; do not modify ───────────
cat > "$WORK/reconciler.go" << 'GOEOF'
package websiteenvtest

import (
	"context"
	"fmt"

	appsv1 "k8s.io/api/apps/v1"
	corev1 "k8s.io/api/core/v1"
	metav1 "k8s.io/apimachinery/pkg/apis/meta/v1"
	"k8s.io/apimachinery/pkg/runtime"
	ctrl "sigs.k8s.io/controller-runtime"
	"sigs.k8s.io/controller-runtime/pkg/client"
	"sigs.k8s.io/controller-runtime/pkg/controller/controllerutil"
)

// WebsiteReconciler reconciles Website objects.
type WebsiteReconciler struct {
	client.Client
	Scheme *runtime.Scheme
}

func (r *WebsiteReconciler) Reconcile(ctx context.Context, req ctrl.Request) (ctrl.Result, error) {
	website := &Website{}
	if err := r.Get(ctx, req.NamespacedName, website); err != nil {
		return ctrl.Result{}, client.IgnoreNotFound(err)
	}
	if err := r.reconcileDeployment(ctx, website); err != nil {
		return ctrl.Result{}, fmt.Errorf("reconcileDeployment: %w", err)
	}
	if err := r.reconcileService(ctx, website); err != nil {
		return ctrl.Result{}, fmt.Errorf("reconcileService: %w", err)
	}
	return ctrl.Result{}, nil
}

func (r *WebsiteReconciler) reconcileDeployment(ctx context.Context, website *Website) error {
	replicas := website.Spec.Replicas
	deploy := &appsv1.Deployment{
		ObjectMeta: metav1.ObjectMeta{
			Name:      website.Name,
			Namespace: website.Namespace,
		},
	}
	_, err := controllerutil.CreateOrUpdate(ctx, r.Client, deploy, func() error {
		deploy.Spec.Replicas = &replicas
		deploy.Spec.Selector = &metav1.LabelSelector{
			MatchLabels: map[string]string{"app": website.Name},
		}
		deploy.Spec.Template = corev1.PodTemplateSpec{
			ObjectMeta: metav1.ObjectMeta{Labels: map[string]string{"app": website.Name}},
			Spec: corev1.PodSpec{
				Containers: []corev1.Container{
					{Name: "web", Image: "nginx:1.27-alpine"},
				},
			},
		}
		return controllerutil.SetControllerReference(website, deploy, r.Scheme)
	})
	return err
}

func (r *WebsiteReconciler) reconcileService(ctx context.Context, website *Website) error {
	svc := &corev1.Service{
		ObjectMeta: metav1.ObjectMeta{
			Name:      website.Name,
			Namespace: website.Namespace,
		},
	}
	_, err := controllerutil.CreateOrUpdate(ctx, r.Client, svc, func() error {
		svc.Spec.Selector = map[string]string{"app": website.Name}
		svc.Spec.Ports = []corev1.ServicePort{
			{Port: 80, Protocol: corev1.ProtocolTCP},
		}
		return controllerutil.SetControllerReference(website, svc, r.Scheme)
	})
	return err
}

// SetupWithManager registers the reconciler with the Manager.
func (r *WebsiteReconciler) SetupWithManager(mgr ctrl.Manager) error {
	return ctrl.NewControllerManagedBy(mgr).
		For(&Website{}).
		Complete(r)
}
GOEOF

# ── suite_test.go — envtest TestMain; do not modify ──────────────────────────
cat > "$WORK/suite_test.go" << 'GOEOF'
package websiteenvtest

import (
	"context"
	"fmt"
	"os"
	"testing"
	"time"

	ctrl "sigs.k8s.io/controller-runtime"
	"sigs.k8s.io/controller-runtime/pkg/client"
	"sigs.k8s.io/controller-runtime/pkg/envtest"
	logf "sigs.k8s.io/controller-runtime/pkg/log"
	"sigs.k8s.io/controller-runtime/pkg/log/zap"
)

// Package-level state shared across all test files.
var (
	testClient client.Client
	testCtx    context.Context
	testCancel context.CancelFunc
)

// TestMain starts a real kube-apiserver + etcd via envtest, registers the
// WebsiteReconciler with a ctrl.Manager, then runs all tests.
//
// KUBEBUILDER_ASSETS must point to a directory containing kube-apiserver and
// etcd binaries.  setup.sh downloads these automatically.  To re-export in a
// new terminal:
//
//	export KUBEBUILDER_ASSETS=$(setup-envtest use 1.29 -p path)
func TestMain(m *testing.M) {
	logf.SetLogger(zap.New(zap.UseDevMode(true)))
	testCtx, testCancel = context.WithCancel(context.Background())

	env := &envtest.Environment{
		CRDDirectoryPaths:     []string{"config/crd/bases"},
		ErrorIfCRDPathMissing: true,
	}

	cfg, err := env.Start()
	if err != nil {
		fmt.Fprintf(os.Stderr, "failed to start envtest: %v\n", err)
		fmt.Fprintf(os.Stderr, "ensure KUBEBUILDER_ASSETS is set (run setup.sh first)\n")
		os.Exit(1)
	}

	scheme := NewScheme()

	testClient, err = client.New(cfg, client.Options{Scheme: scheme})
	if err != nil {
		fmt.Fprintf(os.Stderr, "failed to create test client: %v\n", err)
		_ = env.Stop()
		os.Exit(1)
	}

	mgr, err := ctrl.NewManager(cfg, ctrl.Options{
		Scheme:             scheme,
		MetricsBindAddress: "0",
	})
	if err != nil {
		fmt.Fprintf(os.Stderr, "failed to create manager: %v\n", err)
		_ = env.Stop()
		os.Exit(1)
	}

	if err = (&WebsiteReconciler{
		Client: mgr.GetClient(),
		Scheme: scheme,
	}).SetupWithManager(mgr); err != nil {
		fmt.Fprintf(os.Stderr, "failed to setup reconciler: %v\n", err)
		_ = env.Stop()
		os.Exit(1)
	}

	go func() {
		if err := mgr.Start(testCtx); err != nil {
			fmt.Fprintf(os.Stderr, "manager exited with error: %v\n", err)
		}
	}()

	// Wait for the manager's informer cache to sync before running tests.
	time.Sleep(500 * time.Millisecond)

	code := m.Run()

	testCancel()
	time.Sleep(200 * time.Millisecond)
	if stopErr := env.Stop(); stopErr != nil {
		fmt.Fprintf(os.Stderr, "envtest stop error (non-fatal): %v\n", stopErr)
	}
	os.Exit(code)
}
GOEOF

# ── helpers_test.go — provided, do not modify ────────────────────────────────
cat > "$WORK/helpers_test.go" << 'GOEOF'
package websiteenvtest

import (
	"testing"
	"time"
)

// eventually polls condition every interval until it returns true or timeout
// elapses.  t.Helper() reports failures at the caller's line.
func eventually(t *testing.T, condition func() bool, timeout, interval time.Duration, msg string) {
	t.Helper()
	deadline := time.Now().Add(timeout)
	for time.Now().Before(deadline) {
		if condition() {
			return
		}
		time.Sleep(interval)
	}
	t.Fatalf("condition not met within %s: %s", timeout, msg)
}
GOEOF

# ── reconciler_envtest_test.go — IMPLEMENT THIS FILE ─────────────────────────
cat > "$WORK/reconciler_envtest_test.go" << 'GOEOF'
package websiteenvtest

import (
	"testing"
)

// TestReconcile_EnvtestDeploymentCreated creates a Website CR against the real
// envtest API server and asserts the reconciler produces an owned Deployment.
//
// Steps to implement:
//  1. Create a Namespace named "dojo-envtest-ch08" via testClient.Create.
//  2. Create a Website CR:
//       name="test-site", namespace="dojo-envtest-ch08",
//       Spec.Replicas=2, Spec.URL="https://envtest.example.com"
//  3. Use eventually() to poll (timeout 10s, interval 100ms) until
//     testClient.Get for the Deployment "test-site" in "dojo-envtest-ch08"
//     returns nil error.
//  4. Assert *deploy.Spec.Replicas == 2.
//  5. Assert len(deploy.OwnerReferences) > 0 and
//     deploy.OwnerReferences[0].Name == "test-site".
//
// Available package-level variables (from suite_test.go):
//   testClient  client.Client — connected to the envtest API server
//   testCtx     context.Context — cancelled after all tests complete
//
// Imports you will need:
//   appsv1 "k8s.io/api/apps/v1"
//   corev1 "k8s.io/api/core/v1"
//   metav1 "k8s.io/apimachinery/pkg/apis/meta/v1"
//   "k8s.io/apimachinery/pkg/types"
//   "time"
//
// envtest NOTE: Reconcile runs asynchronously after Create.  An instant Get
// will return not-found.  You MUST use eventually() — not a bare Get.
func TestReconcile_EnvtestDeploymentCreated(t *testing.T) {
	t.Fatal("implement the envtest assertions — see comments above and brief.md")
}
GOEOF

# ── install setup-envtest and download envtest binaries ───────────────────────
echo ""
echo "Locating setup-envtest..."
_SETUP_ENVTEST=$(command -v setup-envtest 2>/dev/null || echo "")
if [ -z "$_SETUP_ENVTEST" ]; then
  _GOBIN=$(go env GOPATH)/bin
  if [ -x "$_GOBIN/setup-envtest" ]; then
    _SETUP_ENVTEST="$_GOBIN/setup-envtest"
  else
    echo "setup-envtest not found — installing (requires network, ~10 s)..."
    go install sigs.k8s.io/controller-runtime/tools/setup-envtest@latest
    _SETUP_ENVTEST="$_GOBIN/setup-envtest"
  fi
fi
echo "Using setup-envtest: $_SETUP_ENVTEST"

echo ""
echo "Downloading envtest binaries for Kubernetes 1.29 (requires network, ~100 MB first run)..."
KUBEBUILDER_ASSETS=$("$_SETUP_ENVTEST" use 1.29 -p path)
export KUBEBUILDER_ASSETS
echo "KUBEBUILDER_ASSETS=$KUBEBUILDER_ASSETS"

echo ""
echo "Work directory     : $WORK"
echo ""
echo "Task               : implement TestReconcile_EnvtestDeploymentCreated in"
echo "                     $WORK/reconciler_envtest_test.go"
echo ""
echo "Prerequisites      : cd $WORK && go mod tidy"
echo "Run tests          : cd $WORK && go test ./... (KUBEBUILDER_ASSETS already set in this shell)"
echo "Verify + flag      : bash courses/course-50-k8s-operators/challenges/08-envtest-unit-reconcile/verify.sh"
echo ""
echo "For new terminals  : export KUBEBUILDER_ASSETS=\$(setup-envtest use 1.29 -p path)"
