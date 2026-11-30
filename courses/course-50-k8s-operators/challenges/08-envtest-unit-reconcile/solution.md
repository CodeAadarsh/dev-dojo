# Solution: Envtest Unit Reconcile

## Complete Implementation

Replace the contents of `reconciler_envtest_test.go` with:

```go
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

func TestReconcile_EnvtestDeploymentCreated(t *testing.T) {
	// 1. Create a unique namespace so this test does not collide with others.
	ns := &corev1.Namespace{
		ObjectMeta: metav1.ObjectMeta{Name: "dojo-envtest-ch08"},
	}
	if err := testClient.Create(testCtx, ns); err != nil {
		t.Fatalf("create namespace: %v", err)
	}
	t.Cleanup(func() { testClient.Delete(context.Background(), ns) })

	// 2. Create the Website CR.  The API server enforces the CRD schema here:
	//    spec.replicas must be >= 1.  Replicas: 0 would return 422.
	website := &Website{
		TypeMeta: metav1.TypeMeta{
			APIVersion: SchemeGroupVersion.String(),
			Kind:       "Website",
		},
		ObjectMeta: metav1.ObjectMeta{
			Name:      "test-site",
			Namespace: "dojo-envtest-ch08",
		},
		Spec: WebsiteSpec{
			Replicas: 2,
			URL:      "https://envtest.example.com",
		},
	}
	if err := testClient.Create(testCtx, website); err != nil {
		t.Fatalf("create website: %v", err)
	}

	// 3. Poll until the Deployment appears.  Reconcile runs asynchronously —
	//    the Watch fires, the work queue receives the event, a goroutine calls
	//    Reconcile.  An instant Get would return not-found.
	deploy := &appsv1.Deployment{}
	eventually(t, func() bool {
		err := testClient.Get(testCtx, types.NamespacedName{
			Name:      "test-site",
			Namespace: "dojo-envtest-ch08",
		}, deploy)
		return err == nil
	}, 10*time.Second, 100*time.Millisecond,
		"Deployment 'test-site' should be created by reconciler")

	// 4. Assert replica count matches the spec.
	if deploy.Spec.Replicas == nil || *deploy.Spec.Replicas != 2 {
		t.Errorf("want Deployment.Spec.Replicas=2, got %v", deploy.Spec.Replicas)
	}

	// 5. Assert owner reference links the Deployment back to the Website.
	//    Without this, kubectl delete website/test-site would orphan the Deployment.
	if len(deploy.OwnerReferences) == 0 {
		t.Fatal("Deployment has no ownerReferences — SetControllerReference was not called")
	}
	if deploy.OwnerReferences[0].Name != "test-site" {
		t.Errorf("ownerReference.Name = %q, want %q",
			deploy.OwnerReferences[0].Name, "test-site")
	}
}
```

---

## Why Each Piece Is Necessary

### Namespace per test

```go
ns := &corev1.Namespace{ObjectMeta: metav1.ObjectMeta{Name: "dojo-envtest-ch08"}}
testClient.Create(testCtx, ns)
t.Cleanup(func() { testClient.Delete(context.Background(), ns) })
```

envtest shares one API server across all tests in the binary (because `TestMain`
starts it once). Without per-test namespaces, `testClient.Create(website)` on a
second run (or in a parallel test) would fail with `AlreadyExists`. Each test
uses a unique namespace so resources do not collide.

`context.Background()` in the cleanup func — not `testCtx` — because `testCtx`
may already be cancelled by the time `t.Cleanup` fires. A cancelled context
makes the Delete a no-op.

### TypeMeta in Create

```go
TypeMeta: metav1.TypeMeta{
    APIVersion: SchemeGroupVersion.String(),
    Kind:       "Website",
},
```

The API server uses TypeMeta to route the request to the right resource handler.
When you omit TypeMeta on Create, `client.Client` looks it up from the scheme.
But being explicit avoids subtle bugs where the scheme lookup fails and the
request goes to the wrong endpoint.

### eventually() — not a bare Get

```go
eventually(t, func() bool {
    err := testClient.Get(testCtx, ..., deploy)
    return err == nil
}, 10*time.Second, 100*time.Millisecond, "...")
```

This is the fundamental difference between envtest and the fake client.

With `fake.NewClientBuilder().Build()`, calling `r.Reconcile(ctx, req)` runs
synchronously in your test goroutine. After it returns, you can `Get` the
Deployment immediately.

With envtest, `testClient.Create(website)` stores the Website in etcd. The
manager's informer detects the new object via a Watch (gRPC stream from the API
server). The event travels through the DeltaFIFO queue → work queue → goroutine
pool → `Reconcile()`. This takes anywhere from 5 ms to 500 ms depending on load.
An instant `Get` will return `not found`.

The `eventually` helper polls every 100 ms with a 10-second deadline. For a
simple create-and-reconcile, it typically fires within 1–3 polls.

### OwnerReference assertion

```go
if len(deploy.OwnerReferences) == 0 {
    t.Fatal("Deployment has no ownerReferences")
}
if deploy.OwnerReferences[0].Name != "test-site" {
    t.Errorf(...)
}
```

`SetControllerReference` writes the owner's UID and name into
`deploy.OwnerReferences`. The Kubernetes garbage collector uses this to cascade
delete the Deployment when the Website is deleted. Testing this in envtest is
meaningful because the API server validates that the referenced UID actually
exists before accepting the ownerReference (fake client skips this validation).

---

## Running the Solution

```bash
export KUBEBUILDER_ASSETS=$(setup-envtest use 1.29 -p path)
cd ~/.kube-dojo-work/course-50/08-envtest-unit-reconcile
go mod tidy
go test ./... -v
```

Expected output (abbreviated):
```
--- PASS: TestReconcile_EnvtestDeploymentCreated (0.42s)
--- PASS: TestHidden_ServiceCreatedViaEnvtest (0.31s)
--- PASS: TestHidden_OwnerReferenceViaEnvtest (0.28s)
--- PASS: TestHidden_ReplicaScaleViaEnvtest (0.35s)
PASS
ok  github.com/dojo/website-envtest  5.183s
```

The 5 seconds is dominated by envtest startup (kube-apiserver + etcd cold start).
Subsequent test runs in the same binary are sub-second.

---

## What envtest Does Not Catch (You Still Need e2e)

| Scenario | Why envtest misses it |
|----------|----------------------|
| Pod scheduling | No scheduler — Pods stay Pending |
| Container image pull | No kubelet — containers never run |
| Liveness/readiness probes | No kubelet to execute them |
| PVC binding | No provisioner — PVCs stay Pending |
| Network policy | No CNI plugin |
| Ingress routing | No ingress controller |
| External DNS | No CoreDNS |
| Operator upgrade path | Requires real cluster with live traffic |
| CRD conversion webhook | Supported in envtest only if you wire the webhook server manually |

The practical rule: envtest tests that your **reconciler logic is correct** given
the API server contract. e2e tests verify that the **application actually works**
when all the other components are present.

For the Website operator, an e2e test would create a Website in a kind cluster,
wait for the Deployment, verify nginx serves a 200 OK on port 80 from inside the
cluster via a curl Pod, and check that deleting the Website cascades to the
Deployment. None of that is possible in envtest.

Your testing pyramid should look like:
- 50–100 fake client unit tests covering every code path
- 20–30 envtest integration tests covering reconcile outcomes and CRD validation
- 5–10 e2e tests covering the happy path and upgrade
