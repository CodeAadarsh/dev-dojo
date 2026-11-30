# Envtest Unit Reconcile

Your team just shipped a Website operator that passed every unit test. The fake
client test suite is green. CI is green. The operator is deployed to staging.
Ten minutes later, the first Website CR is applied — and nothing happens.
The operator logs show a stack trace:

```
panic: website.Spec.Replicas must be >= 1 [recovered]
goroutine 47: validation error
    at reconciler.go:34
```

The CRD schema requires `spec.replicas >= 1`. Your test created the Website with
`Replicas: 0` — the fake client let it through because the fake client does not
enforce CRD schema validation. The real API server rejected any reconcile result
based on that value. The operator is now in a crash loop.

The fix is straightforward. The gap in your testing process is not.

---

## Fake Client vs envtest: The Real Difference

The `controller-runtime/pkg/client/fake` package is an in-memory store. It is
excellent for unit-testing reconcile logic quickly. But it has fundamental gaps
that only show up in production:

| Capability | Fake Client | envtest |
|-----------|-------------|---------|
| CRD schema validation | Not enforced | Enforced (real API server) |
| Admission webhooks | Not supported | Supported |
| Watch events (async) | Synchronous / in-process | Real async events |
| Resource version conflicts | Silently accepted | Properly rejected |
| List filtering (labels, fields) | Partial support | Full support |
| Startup time | ~0 ms | ~3–8 s |
| External deps | None | kube-apiserver + etcd binaries |

The key insight: **the fake client tests your Go logic; envtest tests your
operator against the same code path the production API server runs.**

When you run `go test ./...` with envtest:
- A real `kube-apiserver` binary starts on a random local port
- A real `etcd` binary starts and stores state
- Your CRDs are installed (from YAML files you provide)
- Your `ctrl.Manager` and `WebsiteReconciler` run in a goroutine, watching the
  real API server for events
- Your tests create resources via a real `client.Client` connected to that server
- The reconciler is called **asynchronously** when the Watch fires — you must
  use `Eventually` polling, not an instant `Get`

---

## The envtest Architecture

```
  ┌────────────────────────────────────────────────────────────────────┐
  │  go test ./...  (run from $WORK, KUBEBUILDER_ASSETS set)           │
  │                                                                    │
  │  ┌── TestMain() ───────────────────────────────────────────────┐  │
  │  │                                                             │  │
  │  │  envtest.Environment.Start()                                │  │
  │  │  ┌───────────────────────────────────────────────────────┐  │  │
  │  │  │  kube-apiserver binary  (from KUBEBUILDER_ASSETS)     │  │  │
  │  │  │  etcd binary            (from KUBEBUILDER_ASSETS)     │  │  │
  │  │  │  CRD installed: websites.dojo.io  (from YAML on disk) │  │  │
  │  │  │  Listening: 127.0.0.1:<ephemeral-port>                │  │  │
  │  │  └────────────────────────┬──────────────────────────────┘  │  │
  │  │                           │  *rest.Config                    │  │
  │  │   ctrl.NewManager(cfg)    │                                  │  │
  │  │   reconciler.SetupWithManager(mgr)                          │  │
  │  │   go mgr.Start(ctx)  ◄────┘                                  │  │
  │  │                                                             │  │
  │  └─────────────────────────────────────────────────────────────┘  │
  │                                                                    │
  │  TestReconcile_EnvtestDeploymentCreated(t)                        │
  │                                                                    │
  │   testClient.Create(website) ──────────────► kube-apiserver       │
  │                                                      │            │
  │                                              Watch fires (async)   │
  │                                                      │            │
  │                                              Reconcile() called    │
  │                                                      │            │
  │                                              Deployment created    │
  │                                                      │            │
  │   eventually(func() bool {           ◄───────────────┘            │
  │     err := testClient.Get(deploy)                                 │
  │     return err == nil                                             │
  │   }, 10*time.Second, 100*time.Millisecond,                        │
  │      "Deployment should be created by reconciler")                │
  └────────────────────────────────────────────────────────────────────┘
```

The critical difference from challenge 02: **Reconcile does NOT run synchronously
after `testClient.Create`.** The event travels through the Watch → work queue →
goroutine pool chain. This takes anywhere from a few milliseconds to a few hundred
milliseconds. Your test must poll with a timeout — that is what `eventually()`
does.

---

## Setup

`setup.sh` creates a Go project at `~/.kube-dojo-work/course-50/08-envtest-unit-reconcile/` with:

- `go.mod` — module `github.com/dojo/website-envtest`, deps on controller-runtime v0.17.3
- `website_types.go` — Website CR types (do not modify)
- `reconciler.go` — **complete, working reconciler** (do not modify — the reconciler is correct)
- `config/crd/bases/dojo.io_websites.yaml` — CRD YAML that envtest loads at startup
- `suite_test.go` — `TestMain` that starts envtest + manager (do not modify)
- `helpers_test.go` — `eventually()` helper (do not modify)
- `reconciler_envtest_test.go` — **YOUR TASK**: implement the envtest test assertions

setup.sh also installs the envtest binaries via `setup-envtest` and sets
`KUBEBUILDER_ASSETS`. This can take a minute on first run (downloads ~100 MB).

---

## Prerequisites

```bash
# After setup.sh completes:
cd ~/.kube-dojo-work/course-50/08-envtest-unit-reconcile
go mod tidy   # download Go deps (internet required once, ~30 s)
```

The `KUBEBUILDER_ASSETS` environment variable must point to a directory
containing `kube-apiserver` and `etcd` binaries. `setup.sh` sets this for you.
If you open a new terminal, re-export it:

```bash
export KUBEBUILDER_ASSETS=$(setup-envtest use 1.29 -p path)
```

---

## Mission

Implement `TestReconcile_EnvtestDeploymentCreated` in `reconciler_envtest_test.go`.

The test must:

1. **Create a Namespace** named `"dojo-envtest-ch08"` via `testClient.Create`
2. **Create a Website CR** with:
   - `name: "test-site"`, `namespace: "dojo-envtest-ch08"`
   - `spec.replicas: 2`, `spec.url: "https://envtest.example.com"`
3. **Poll with `eventually()`** until a `*appsv1.Deployment` named `"test-site"`
   exists in `"dojo-envtest-ch08"` (timeout: 10s, interval: 100ms)
4. **Assert** `*deploy.Spec.Replicas == 2`
5. **Assert** `len(deploy.OwnerReferences) > 0` and
   `deploy.OwnerReferences[0].Name == "test-site"`

The package-level variables from `suite_test.go` that you need:
- `testClient` — `client.Client` connected to the envtest API server
- `testCtx` — `context.Context` cancelled after all tests complete

---

## Verify Checks

`verify.sh` ships a hidden test file and runs `go test ./...`. Everything below
must pass for the flag to print:

| Test | What it checks |
|------|----------------|
| `TestReconcile_EnvtestDeploymentCreated` (yours) | Deployment created with replicas=2, ownerRef set |
| `TestHidden_ServiceCreatedViaEnvtest` | Service created by reconciler (port 80) |
| `TestHidden_OwnerReferenceViaEnvtest` | Deployment ownerReference.name matches Website name |
| `TestHidden_ReplicaScaleViaEnvtest` | Deployment.spec.replicas matches Website.spec.replicas=3 |

Your test (`TestReconcile_EnvtestDeploymentCreated`) currently calls `t.Fatal`
and will fail until you implement the assertions. The hidden tests will pass as
long as envtest starts correctly and you have not modified the provided reconciler.

---

## Gotchas

**t.Fatal in a goroutine calls panic, not test failure.** Never call `t.Fatal`
from a goroutine started inside a test. Use a channel to send errors back to
the test goroutine, or use `t.Errorf` + return.

**TypeMeta is empty after Get.** The API server does not round-trip GVK in
responses. `website.APIVersion` and `website.Kind` will be empty after
`testClient.Get`. This does NOT break `SetControllerReference` — it looks up
the GVK from the scheme, not from TypeMeta.

**Namespace deletion is eventually consistent.** When `t.Cleanup` deletes a
namespace, the deletion is asynchronous. If two tests use the same namespace
name and the second runs immediately after the first, the namespace may still
be in Terminating state. Use unique namespace names per test (the hidden tests
each use a unique name).

**CRD schema is enforced.** Unlike the fake client, envtest rejects objects that
violate the CRD schema. The Website CRD requires `spec.replicas >= 1`. Creating
a Website with `Replicas: 0` will return a 422 Unprocessable Entity from
`testClient.Create`.

---

## Deep Dive: What envtest Still Does Not Cover

envtest runs a minimal control plane (kube-apiserver + etcd). The scheduler,
kubelet, kube-controller-manager, and DNS are not present. This means:

- Pods are never scheduled (Deployments are created but pods stay Pending)
- `readinessProbe` and `livenessProbe` are never evaluated
- PersistentVolumeClaims are never bound
- Services do not get real external IPs (only ClusterIP via envtest's stub)
- DNS (`website.dojo.svc.cluster.local`) does not resolve

For these scenarios, you need true end-to-end tests with a real cluster (kind,
minikube, or a CI cluster). The testing pyramid for operators is:

```
     /\
    /  \     e2e tests (kind/real cluster): ~5-10 tests
   /    \    test the full lifecycle, upgrade, failure
  /──────\
 /        \  envtest integration tests: ~20-30 tests
/          \ test reconcile behavior, webhook policy, CRD validation
/────────────\
/            \ fake client unit tests: ~50-100 tests
/              \ test logic branches, error paths, TDD
└──────────────┘
```

The rule of thumb: use the fake client for logic tests (fast, cheap, no deps),
envtest for integration tests (slower, requires binaries), and e2e only for
the happy path and upgrade scenarios (expensive, real cluster required).

---

## Verify

```bash
bash courses/course-50-k8s-operators/challenges/08-envtest-unit-reconcile/verify.sh
```
