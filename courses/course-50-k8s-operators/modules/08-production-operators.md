# Production Operators

The Prometheus Operator has been in production since 2016 and manages Prometheus clusters in thousands of organizations. cert-manager handles certificate lifecycle for millions of certificates per day. CloudNativePG runs production PostgreSQL at multiple Fortune 500 companies. All of these started as simple Level 1 operators (apply some resources when a CRD is created) and evolved toward higher maturity levels over years of production incidents, feature requests, and hard-won operational experience. This module covers what it takes to get from "my operator works in kind" to "my operator runs safely in production clusters used by hundreds of developers."

---

## 1. The Operator Maturity Model

The [OperatorHub maturity model](https://operatorhub.io/getting-started) defines five levels:

```
Level 1: Basic Install
  - Automated application provisioning and configuration management
  - Creates the necessary K8s resources (Deployments, Services, ConfigMaps)
  - Most operators start here

Level 2: Seamless Upgrades
  - Supports patch and minor version upgrades of the application and operator
  - Handles schema migrations between CRD versions
  - Zero-downtime operator upgrades

Level 3: Full Lifecycle
  - Application lifecycle, storage lifecycle (backup, failure recovery)
  - Knows how to take a backup, restore from backup, detect and recover from failure

Level 4: Deep Insights
  - Metrics, alerts, log processing, and workload analysis
  - Custom dashboards, operator-generated alerts
  - Application-aware health checks

Level 5: Auto Pilot
  - Horizontal/vertical scaling based on metrics
  - Configuration tuning (e.g., auto-tune Postgres memory based on node size)
  - Anomaly detection
```

Realistic production target: **Level 2–3**. Most operators that claim Level 4–5 on OperatorHub are aspirational. Getting to Level 3 (reliable backup/restore) is the difference between "cool demo" and "production-critical infrastructure."

For the Website operator: Level 1 is what we've built. Level 2 adds CRD versioning + zero-downtime operator upgrades. Level 3 would add "export traffic snapshot" + "restore from snapshot."

---

## 2. Leader Election

A production operator runs multiple replicas for HA. Without leader election, all replicas try to reconcile the same objects simultaneously → resource conflicts, duplicate creation, reconcile loop storms.

Controller-runtime uses a Kubernetes `Lease` resource for leader election:

```go
mgr, err := ctrl.NewManager(ctrl.GetConfigOrDie(), ctrl.Options{
    Scheme:                        scheme,
    MetricsBindAddress:            ":8080",
    HealthProbeBindAddress:        ":8081",
    LeaderElection:                true,
    LeaderElectionID:              "website-operator.dojo.io",
    // How long a leader lease lasts — the leader renews before expiry.
    // Shorter = faster failover; longer = fewer API calls.
    LeaseDuration:                 15 * time.Second,
    // How often the leader renews the lease.
    RenewDeadline:                 10 * time.Second,
    // How often non-leaders poll to check if the lease is available.
    RetryPeriod:                   2 * time.Second,
})
```

Leader election timeline:

```
Replica A        Replica B        Lease resource (kube-system)
   │                │                      │
   ├── try acquire ─────────────────────► LeaseHeld=A, expiry=t+15s
   │                │                      │
   │  (leader - runs controllers)          │
   ├── renew every 10s ──────────────────► LeaseHeld=A, expiry=t+25s
   │                │                      │
   │   CRASH        │                      │
   ×                │                      │
                    │  wait for expiry      │
                    ├── try acquire ──────► LeaseHeld=B, expiry=t+45s
                    │                      │
                    │  (new leader)
```

**What happens during leader election:**
- Non-leaders sit idle — the informer cache is populated and healthy, but Reconcile is never called.
- When the leader crashes, the longest the cluster waits is `LeaseDuration` (15s default) before a new leader acquires the lease.
- The new leader's cache is already warm (it was watching since startup), so the first reconcile is fast.

RBAC required for leader election:

```yaml
# +kubebuilder:rbac:groups=coordination.k8s.io,resources=leases,verbs=get;list;watch;create;update;patch;delete
```

---

## 3. The Production cmd/main.go

```go
// cmd/main.go
package main

import (
    "context"
    "flag"
    "os"
    "time"

    appsv1 "k8s.io/api/apps/v1"
    corev1 "k8s.io/api/core/v1"
    "k8s.io/apimachinery/pkg/runtime"
    utilruntime "k8s.io/apimachinery/pkg/util/runtime"
    clientgoscheme "k8s.io/client-go/kubernetes/scheme"
    ctrl "sigs.k8s.io/controller-runtime"
    "sigs.k8s.io/controller-runtime/pkg/healthz"
    "sigs.k8s.io/controller-runtime/pkg/log/zap"

    websitev1 "github.com/dojo/website-operator/api/v1"
    "github.com/dojo/website-operator/internal/controller"
)

var (
    scheme   = runtime.NewScheme()
    setupLog = ctrl.Log.WithName("setup")
)

func init() {
    utilruntime.Must(clientgoscheme.AddToScheme(scheme))
    utilruntime.Must(websitev1.AddToScheme(scheme))
    // Add apps/v1 and core/v1 explicitly for watching Deployments and Services
    utilruntime.Must(appsv1.AddToScheme(scheme))
    utilruntime.Must(corev1.AddToScheme(scheme))
}

func main() {
    var metricsAddr, probeAddr, leaderElectionID string
    var enableLeaderElection bool
    flag.StringVar(&metricsAddr, "metrics-bind-address", ":8080", "The address the metric endpoint binds to.")
    flag.StringVar(&probeAddr, "health-probe-bind-address", ":8081", "The address the probe endpoint binds to.")
    flag.StringVar(&leaderElectionID, "leader-election-id", "website-operator.dojo.io", "Leader election ID.")
    flag.BoolVar(&enableLeaderElection, "leader-elect", false, "Enable leader election for controller manager.")
    opts := zap.Options{Development: false}
    opts.BindFlags(flag.CommandLine)
    flag.Parse()

    ctrl.SetLogger(zap.New(zap.UseFlagOptions(&opts)))

    mgr, err := ctrl.NewManager(ctrl.GetConfigOrDie(), ctrl.Options{
        Scheme:                 scheme,
        MetricsBindAddress:     metricsAddr,
        HealthProbeBindAddress: probeAddr,
        LeaderElection:         enableLeaderElection,
        LeaderElectionID:       leaderElectionID,
        LeaseDuration:          func() *time.Duration { d := 15 * time.Second; return &d }(),
        RenewDeadline:          func() *time.Duration { d := 10 * time.Second; return &d }(),
        RetryPeriod:            func() *time.Duration { d := 2 * time.Second; return &d }(),
    })
    if err != nil {
        setupLog.Error(err, "unable to start manager")
        os.Exit(1)
    }

    if err = (&controller.WebsiteReconciler{
        Client: mgr.GetClient(),
        Scheme: mgr.GetScheme(),
    }).SetupWithManager(mgr); err != nil {
        setupLog.Error(err, "unable to create controller", "controller", "Website")
        os.Exit(1)
    }

    if err := mgr.AddHealthzCheck("healthz", healthz.Ping); err != nil {
        setupLog.Error(err, "unable to set up health check")
        os.Exit(1)
    }
    if err := mgr.AddReadyzCheck("readyz", healthz.Ping); err != nil {
        setupLog.Error(err, "unable to set up ready check")
        os.Exit(1)
    }

    setupLog.Info("starting manager")
    if err := mgr.Start(ctrl.SetupSignalHandler()); err != nil {
        setupLog.Error(err, "problem running manager")
        os.Exit(1)
    }
}
```

---

## 4. RBAC Least-Privilege

The principle: grant only the verbs and resources your controller actually uses. Never `*`. A compromised operator pod with overly broad RBAC is a lateral movement vector.

For the Website operator, the minimum required RBAC:

```yaml
apiVersion: rbac.authorization.k8s.io/v1
kind: ClusterRole
metadata:
  name: website-operator-manager-role
rules:
- apiGroups: ["dojo.io"]
  resources: ["websites"]
  verbs: ["get", "list", "watch", "create", "update", "patch", "delete"]
- apiGroups: ["dojo.io"]
  resources: ["websites/status"]
  verbs: ["get", "update", "patch"]
- apiGroups: ["dojo.io"]
  resources: ["websites/finalizers"]
  verbs: ["update"]
- apiGroups: ["apps"]
  resources: ["deployments"]
  verbs: ["get", "list", "watch", "create", "update", "patch", "delete"]
- apiGroups: [""]
  resources: ["services"]
  verbs: ["get", "list", "watch", "create", "update", "patch", "delete"]
- apiGroups: [""]
  resources: ["events"]
  verbs: ["create", "patch"]
- apiGroups: ["coordination.k8s.io"]
  resources: ["leases"]
  verbs: ["get", "list", "watch", "create", "update", "patch", "delete"]
```

What is NOT granted:
- `pods` (not needed — Deployments manage pods)
- `configmaps` (not needed for basic Website operation)
- `secrets` (never unless you explicitly need to read secrets)
- `*` on any resource or verb

Audit: periodically run `kubectl auth can-i --list --as=system:serviceaccount:dojo-operators:website-operator-sa` and remove anything unexpected.

---

## 5. Testing with envtest

`envtest` starts a real API server and etcd binary in-process, without scheduler, kubelet, or other controllers. Your reconciler runs against a real (but minimal) Kubernetes API.

```go
// internal/controller/suite_test.go
package controller_test

import (
    "context"
    "testing"

    . "github.com/onsi/ginkgo/v2"
    . "github.com/onsi/gomega"
    "k8s.io/client-go/rest"
    "sigs.k8s.io/controller-runtime/pkg/envtest"
    logf "sigs.k8s.io/controller-runtime/pkg/log"
    "sigs.k8s.io/controller-runtime/pkg/log/zap"

    appsv1 "k8s.io/api/apps/v1"
    corev1 "k8s.io/api/core/v1"
    "k8s.io/apimachinery/pkg/runtime"
    utilruntime "k8s.io/apimachinery/pkg/util/runtime"
    clientgoscheme "k8s.io/client-go/kubernetes/scheme"
    ctrl "sigs.k8s.io/controller-runtime"
    "sigs.k8s.io/controller-runtime/pkg/client"

    websitev1 "github.com/dojo/website-operator/api/v1"
)

var (
    cfg     *rest.Config
    testEnv *envtest.Environment
    scheme  = runtime.NewScheme()
    ctx     context.Context
    cancel  context.CancelFunc
)

func TestWebsiteController(t *testing.T) {
    RegisterFailHandler(Fail)
    RunSpecs(t, "Website Controller Suite")
}

var _ = BeforeSuite(func() {
    logf.SetLogger(zap.New(zap.WriteTo(GinkgoWriter), zap.UseDevMode(true)))

    ctx, cancel = context.WithCancel(context.Background())

    // Register schemes
    utilruntime.Must(clientgoscheme.AddToScheme(scheme))
    utilruntime.Must(websitev1.AddToScheme(scheme))
    utilruntime.Must(appsv1.AddToScheme(scheme))
    utilruntime.Must(corev1.AddToScheme(scheme))

    By("bootstrapping test environment")
    testEnv = &envtest.Environment{
        // Path to CRD YAML files — generated by make manifests
        CRDDirectoryPaths:     []string{"../../config/crd/bases"},
        ErrorIfCRDPathMissing: true,
    }

    var err error
    // KUBEBUILDER_ASSETS must point to envtest binaries (kube-apiserver, etcd)
    // Install with: go run sigs.k8s.io/controller-runtime/tools/setup-envtest@latest use
    cfg, err = testEnv.Start()
    Expect(err).NotTo(HaveOccurred())
    Expect(cfg).NotTo(BeNil())

    k8sClient, err := client.New(cfg, client.Options{Scheme: scheme})
    Expect(err).NotTo(HaveOccurred())

    mgr, err := ctrl.NewManager(cfg, ctrl.Options{
        Scheme: scheme,
        // Disable metrics in tests
        MetricsBindAddress: "0",
    })
    Expect(err).NotTo(HaveOccurred())

    err = (&WebsiteReconciler{
        Client: mgr.GetClient(),
        Scheme: mgr.GetScheme(),
    }).SetupWithManager(mgr)
    Expect(err).NotTo(HaveOccurred())

    // Suppress unused variable warning — k8sClient used in Describe blocks
    _ = k8sClient

    go func() {
        defer GinkgoRecover()
        err = mgr.Start(ctx)
        Expect(err).NotTo(HaveOccurred())
    }()
})

var _ = AfterSuite(func() {
    cancel()
    By("tearing down the test environment")
    Expect(testEnv.Stop()).To(Succeed())
})
```

Installing envtest binaries:

```bash
# Install setup-envtest tool
go install sigs.k8s.io/controller-runtime/tools/setup-envtest@latest

# Download binaries for a specific K8s version
setup-envtest use 1.29 --bin-dir /usr/local/kubebuilder/bin

# Set the environment variable before running tests
export KUBEBUILDER_ASSETS=$(setup-envtest use 1.29 -p path)
go test ./...
```

---

## 6. Fake Client vs envtest

| | Fake Client | envtest |
|-|-------------|---------|
| Speed | Very fast (ms per test) | Slower (seconds to start, ms per test after) |
| Admission webhooks | Not supported | Supported |
| CRD schema validation | Not enforced | Enforced |
| API server realism | Minimal | High (real API server) |
| Watch events | Synchronous (not real async) | Real async (requires Eventually) |
| External dependencies | None | kube-apiserver + etcd binaries |

Use fake client for: unit testing reconcile logic, testing specific conditional paths, TDD while developing. Use envtest for: integration tests, testing webhook behavior, testing that CRD schema validation rejects bad objects, testing watch-driven behavior.

---

## 7. Real Operators to Study

**Prometheus Operator** (`github.com/prometheus-operator/prometheus-operator`)
- Study: how ServiceMonitor CRDs trigger Prometheus configuration reload without restarting Prometheus. The pattern of watching many object types (ServiceMonitor, PodMonitor, ProbeRule) and generating a single computed output (Prometheus config) is applicable to any "aggregator" operator.
- Level: 3–4. Used in production by thousands of clusters.

**cert-manager** (`github.com/cert-manager/cert-manager`)
- Study: the multi-step ACME flow as a chain of owned resources. Each step (Order, Challenge) has its own controller and status. The Certificate controller watches Order status, the Order controller watches Challenge status. This "nested owned resources" pattern is how you model multi-step workflows.
- Also study: the conversion webhook implementation (v1alpha2 → v1beta1 → v1 progression).
- Level: 3. Handles its own backup (cert renewal), failure recovery (re-request on challenge failure).

**CloudNativePG** (`github.com/cloudnative-pg/cloudnative-pg`)
- Study: Level 4–5 implementation. The Cluster controller manages PostgreSQL primary + replicas, handles automatic failover, streaming replication lag as a status condition, and WAL archiving to object storage. Study how complex multi-step state machines are implemented with explicit phase tracking in status.

---

## 8. Upgrade and Migration Strategy

Zero-downtime operator upgrades:
1. Deploy the new operator version alongside the old one (with leader election — only one active)
2. The new leader takes over when the old one's lease expires or is released
3. The first reconcile of the new version must handle objects created by the old version (backward compatibility)

**CRD version migration:**
Never remove a field that existing stored objects may have. The safe approach:
1. Add the new field (optional, with a default)
2. Deploy and let the controller normalize all objects to the new schema
3. Only then mark the old field deprecated and add a conversion webhook

```
v1alpha1 → v1 migration:
1. Ship v1 schema (additive changes only — new optional fields)
2. Set storage version = v1 (new objects stored as v1)
3. Migrate existing v1alpha1 objects by running a one-time batch reconcile
4. After all objects are v1, optionally implement conversion webhook to serve v1alpha1 reads
```

**Drain on SIGTERM:**
Controller-runtime handles SIGTERM gracefully: `ctrl.SetupSignalHandler()` returns a context that is cancelled on SIGTERM. The Manager stops accepting new work and allows in-flight reconciles to complete (up to a configurable grace period). Do not add `time.Sleep` after `mgr.Start()` — the Manager's internal drain handles it.

---

## Debugging

| Symptom | Likely cause | Fix |
|---------|-------------|-----|
| Two operator replicas both running reconciles (conflicts, duplicate resources) | Leader election disabled or LeaderElectionID not set | Set `LeaderElection: true, LeaderElectionID: "operator.domain.io"` in Manager options; ensure `coordination.k8s.io/leases` RBAC is granted |
| Operator stuck at "waiting to acquire leader election lock" | Old operator pod holding the lease (crash loop, no SIGTERM handling) | Delete the Lease resource in the operator namespace: `kubectl delete lease website-operator.dojo.io -n dojo-operators` |
| envtest fails with "failed to start control plane" | KUBEBUILDER_ASSETS not set, or points to wrong directory | Run `setup-envtest use 1.29 -p path` and export the result to KUBEBUILDER_ASSETS |
| `go test` passes on fake client but fails on envtest | CRD schema validation rejects the test object (passes fake client which doesn't validate) | Fix the test objects to match the CRD schema (all required fields present, values in range) |
| Controller has correct RBAC but permission errors in production | RBAC applied to wrong namespace (Role instead of ClusterRole for cluster-scoped resource) | Cluster-scoped resources need ClusterRole + ClusterRoleBinding; namespace-scoped need Role + RoleBinding in the correct namespace |

---

## Checkpoint

**1. What level in the operator maturity model does "handles zero-downtime upgrades" correspond to, and what specifically does it require?**

Level 2: Seamless Upgrades. It requires: (a) the operator itself supports rolling upgrades (leader election so only one replica is active, the new version takes over the lease), (b) CRD schema changes are backward-compatible (no removed fields), (c) the reconciler can handle objects created by the previous version (tolerates missing optional fields that the new version adds).

**2. How does leader election prevent duplicate reconciles across multiple operator replicas?**

Controller-runtime uses a Kubernetes Lease resource. Only one replica holds the lease at a time (the leader). Non-leaders sit idle — their informer caches are warmed but `Reconcile` is never called. When the leader crashes, the lease expires after `LeaseDuration` and a non-leader acquires it. Only then does the new leader begin calling `Reconcile`.

**3. What is the minimum RBAC a Website operator needs? Name the resources and verbs.**

Websites: get, list, watch, update, patch, delete. Websites/status: get, update, patch. Websites/finalizers: update. Deployments: get, list, watch, create, update, patch, delete. Services: get, list, watch, create, update, patch, delete. Events: create, patch. Leases (coordination.k8s.io): get, list, watch, create, update, patch, delete (for leader election).

**4. What is the difference between envtest and the fake client? When should you use each?**

Fake client: synchronous, in-memory, no API server, no schema validation, fast. Use for unit testing reconcile logic (test conditionals, error paths, state transitions). envtest: real API server + etcd binary, enforces CRD schema, runs real admission, supports webhooks, Watch is asynchronous. Use for integration tests that must behave like a real cluster, or when testing webhook behavior.

**5. How do you install envtest binaries? What environment variable must be set?**

Install `setup-envtest`: `go install sigs.k8s.io/controller-runtime/tools/setup-envtest@latest`. Download binaries: `setup-envtest use 1.29 --bin-dir /usr/local/kubebuilder/bin`. Set the env var: `export KUBEBUILDER_ASSETS=$(setup-envtest use 1.29 -p path)`. Then `go test ./...` will use those binaries.

**6. What is the safe procedure for migrating from CRD v1alpha1 to v1?**

1. Add v1 as an additional served version in the CRD (keep v1alpha1 served). 2. Make all new fields in v1 optional with defaults so existing v1alpha1 objects are valid when read as v1. 3. Set storage version to v1. 4. Run a migration job that reads all existing objects and writes them back as v1. 5. After all objects are v1 in storage, optionally drop v1alpha1 from `served`. 6. Add a conversion webhook only if the schemas are incompatible (field renames, type changes).

**7. What do Prometheus Operator, cert-manager, and CloudNativePG each teach that is worth studying?**

Prometheus Operator: how to watch many input resources and compute a single aggregated output (the generated Prometheus config). The key pattern: separate "gather" controllers (watch ServiceMonitors) from "reconcile" controllers (write Prometheus config). cert-manager: how to implement multi-step workflows as chains of owned child resources, each with their own controller and status conditions. CloudNativePG: a Level 4–5 operator — how to encode complex stateful system behavior (primary/replica promotion, WAL archiving) in a reconciler with explicit phase tracking in status.

➡ You have completed all 8 modules. Proceed to the challenges to validate each concept against a live kind cluster.
