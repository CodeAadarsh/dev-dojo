# The Controller Pattern

The Prometheus Operator watches tens of thousands of ServiceMonitor objects across hundreds of namespaces and keeps Prometheus scrape configurations in sync — no human intervention required. The cert-manager controller renews expiring certificates automatically days before they expire. Both are controllers: processes that observe the world, compare it to a declared goal, and act to close the gap. This module explains the foundational pattern that makes all of that possible.

---

## 1. Declarative vs Imperative

Imperative: you tell the system *what to do*. `kubectl scale deployment my-app --replicas=5` says "set it to 5 right now." If the command fails, you must retry. If the system crashes after the command succeeds but before the pods start, there is no record of your intent.

Declarative: you tell the system *what you want*. A Deployment with `spec.replicas: 5` says "I want five replicas, always." The system is responsible for achieving and maintaining that state. If a pod crashes, the system notices the gap and creates a replacement without any human action.

Kubernetes is built entirely on the declarative model. Every resource is a *desired state declaration*. The gap between desired and actual state is the job description of a controller.

The practical difference becomes clear at scale. With imperative tooling you need N people issuing N commands and monitoring N things. With declarative controllers you define the goal once and the system self-heals continuously.

---

## 2. Desired State vs Observed State

A controller's job is precisely defined: **bring observed state into alignment with desired state**.

```
desired state  ──────┐
                     ▼
              [ controller ]  ──→  acts to close the gap
                     ▲
observed state ──────┘
```

For a Deployment controller:
- **Desired state**: `spec.replicas: 3`
- **Observed state**: count of running pods matching the selector
- **Action when gap exists**: create or delete pods

For a Website operator (the running example in this course):
- **Desired state**: `Website.spec.replicas: 2, spec.url: https://example.com`
- **Observed state**: a Deployment named after the Website with 2 replicas; a Service exposing port 80
- **Action when gap exists**: create the Deployment/Service, or patch them to match

The controller does not care *why* the gap exists. It does not distinguish "user just created the CR" from "pod was evicted" from "someone manually deleted the Deployment." It sees a gap and closes it.

---

## 3. The Reconcile Loop

Every Kubernetes controller — built-in and custom — is structured around a single function called `Reconcile`. The controller-runtime framework calls this function with the name and namespace of an object that needs attention.

```
object change (or timer, or startup) 
        │
        ▼
  RateLimitingQueue (deduplicated, exponential back-off)
        │
        ▼
  Reconcile(ctx, Request{NamespacedName: "dojo-ns/my-website"})
        │
        ├── 1. Read current state from the cache
        ├── 2. Compute the gap (desired vs observed)
        ├── 3. Act (create / patch / delete child resources)
        ├── 4. Update status to reflect what was observed
        └── 5. Return (done, or requeue)
```

The return value drives the next invocation:

```go
return ctrl.Result{}, nil                             // done; wait for the next watch event
return ctrl.Result{RequeueAfter: 30 * time.Second}, nil  // poll in 30 s
return ctrl.Result{}, fmt.Errorf("external API down") // error; exponential back-off retry
return ctrl.Result{Requeue: true}, nil                // immediate requeue — use sparingly
```

The last form (`Requeue: true`) creates a tight loop if used in a success path. Avoid it. Use `RequeueAfter` when you need to poll, and return an error when you need retry-with-backoff.

---

## 4. Level-Triggered vs Edge-Triggered

This distinction is the most important conceptual difference between event-driven systems and Kubernetes controllers.

**Edge-triggered**: the system reacts to the *change* (the edge). If you miss the event, you miss the action.

**Level-triggered**: the system reacts to the *current state* (the level). The system periodically checks "is state correct?" and acts if not. It does not matter if previous events were missed.

Kubernetes controllers are **level-triggered**. When `Reconcile` is called, it does not receive the delta (what changed). It receives a name and namespace, looks up the current state, and acts on what it finds — whether the trigger was a creation, an update, a deletion, a pod crash, or the controller restarting after a crash.

This is why:
- A controller restart causes all watched objects to be re-queued. The reconcile runs for every existing object on startup. If the reconcile is idempotent, this is harmless and correct.
- Rapid-fire updates to the same object are deduplicated by the work queue. Five quick changes produce one reconcile against the latest state.
- A bug that causes the controller to crash does not permanently miss work. When it restarts, it re-processes everything.

The edge-triggered model (e.g., some event bus systems) would require storing every event and replaying them in order after a crash. Level-triggered avoids that complexity entirely.

```go
// Level-triggered: acts on what IS, not on what CHANGED
func (r *WebsiteReconciler) Reconcile(ctx context.Context, req ctrl.Request) (ctrl.Result, error) {
    var website websitev1.Website
    if err := r.Get(ctx, req.NamespacedName, &website); err != nil {
        // IsNotFound is normal: object was deleted between enqueue and reconcile
        return ctrl.Result{}, client.IgnoreNotFound(err)
    }

    // We do not know WHY we were called (create? update? crash recovery? timer?).
    // We only ask: does the world match what this Website declares?
    // The answer is the same whether this is the first reconcile or the hundredth.

    return r.reconcileChildren(ctx, &website)
}
```

---

## 5. Control Theory Analogy

A controller in control theory is a system that maintains a process variable at a setpoint by continuously measuring and correcting:

```
setpoint (desired) ──────► [ controller ] ──► actuator ──► process
                                 ▲                              │
                                 └──────── sensor ──────────────┘
                                         (observed state)
```

A PID controller (Proportional-Integral-Derivative) measures the error (setpoint − process variable) and applies a correction. The key insight: the controller acts continuously, even when nothing changed, because the process can drift at any time.

Your Kubernetes operator is exactly this. The Deployment spec is the setpoint. The running pod count is the process variable. Your reconciler is the PID controller. The "sensor" is the informer cache (the observed state of the cluster). The "actuator" is `r.Create` / `r.Patch` / `r.Delete`.

The analogy breaks down in one place: a PID controller adjusts a continuous signal proportionally. A Kubernetes controller makes discrete decisions (create this resource, patch that field). But the feedback loop structure — measure, compare, act, repeat — is identical.

---

## 6. Idempotent Reconciliation

The reconcile loop runs many times for every object over its lifetime: on creation, on each update, after each error, on controller restart, and periodically via `RequeueAfter`. **If the reconcile is not idempotent, the second call corrupts state.**

Idempotent: calling a function N times with the same input produces the same result as calling it once.

The pattern that guarantees idempotency: **check before act**.

```go
// NON-idempotent — creates a duplicate on each reconcile call
func (r *WebsiteReconciler) reconcileConfigMap(ctx context.Context, w *websitev1.Website) error {
    cm := buildConfigMap(w)
    return r.Create(ctx, cm) // fails on second call: "already exists"
}

// Idempotent — creates only if absent, no-op if present
func (r *WebsiteReconciler) reconcileConfigMap(ctx context.Context, w *websitev1.Website) error {
    var existing corev1.ConfigMap
    err := r.Get(ctx, types.NamespacedName{Name: w.Name, Namespace: w.Namespace}, &existing)
    if apierrors.IsNotFound(err) {
        cm := buildConfigMap(w)
        return r.Create(ctx, cm)
    }
    return err // nil (exists) or a real error
}
```

The idiomatic controller-runtime approach uses `controllerutil.CreateOrUpdate`, which does the get-then-create-or-patch atomically:

```go
func (r *WebsiteReconciler) reconcileConfigMap(ctx context.Context, w *websitev1.Website) error {
    cm := &corev1.ConfigMap{
        ObjectMeta: metav1.ObjectMeta{
            Name:      w.Name,
            Namespace: w.Namespace,
        },
    }
    _, err := controllerutil.CreateOrUpdate(ctx, r.Client, cm, func() error {
        // This mutate func is called for BOTH create and update.
        // Always set the desired state here unconditionally.
        cm.Data = map[string]string{"url": w.Spec.URL}
        return controllerutil.SetControllerReference(w, cm, r.Scheme)
    })
    return err
}
```

The mutate func is called by `CreateOrUpdate` whether the object exists or not. Set all desired fields unconditionally in the mutate func. Never conditionally skip a field — that's the source of drift.

---

## 7. The Full Reconcile Shape

The canonical structure of a production reconciler:

```go
import (
    "context"
    "fmt"

    apierrors "k8s.io/apimachinery/pkg/api/errors"
    ctrl "sigs.k8s.io/controller-runtime"
    "sigs.k8s.io/controller-runtime/pkg/client"
    "sigs.k8s.io/controller-runtime/pkg/controller/controllerutil"

    websitev1 "github.com/dojo/website-operator/api/v1"
)

const websiteFinalizer = "dojo.io/website-cleanup"

func (r *WebsiteReconciler) Reconcile(ctx context.Context, req ctrl.Request) (ctrl.Result, error) {
    log := log.FromContext(ctx).WithValues("website", req.NamespacedName)

    // 1. Fetch the resource. IsNotFound is a normal race condition, not an error.
    var website websitev1.Website
    if err := r.Get(ctx, req.NamespacedName, &website); err != nil {
        return ctrl.Result{}, client.IgnoreNotFound(err)
    }

    // 2. Deletion path: handle cleanup before the object is gone.
    if !website.DeletionTimestamp.IsZero() {
        return r.handleDeletion(ctx, &website)
    }

    // 3. Ensure finalizer is registered while the object is alive.
    if !controllerutil.ContainsFinalizer(&website, websiteFinalizer) {
        controllerutil.AddFinalizer(&website, websiteFinalizer)
        // Update triggers a Watch event → next reconcile has the finalizer present.
        return ctrl.Result{}, r.Update(ctx, &website)
    }

    // 4. Reconcile child resources toward desired state.
    if err := r.reconcileDeployment(ctx, &website); err != nil {
        return ctrl.Result{}, fmt.Errorf("reconcile deployment: %w", err)
    }
    if err := r.reconcileService(ctx, &website); err != nil {
        return ctrl.Result{}, fmt.Errorf("reconcile service: %w", err)
    }

    // 5. Update status to reflect current observed state.
    if err := r.updateStatus(ctx, &website); err != nil {
        return ctrl.Result{}, fmt.Errorf("update status: %w", err)
    }

    log.Info("reconciled successfully")
    return ctrl.Result{}, nil
}
```

Each step is a separate concern. Each step may return early if it encounters an error — the error propagates back to the work queue which schedules a retry with exponential back-off. The next retry starts at step 1 (fetch the resource fresh from the cache) — it never resumes mid-reconcile.

---

## Debugging

| Symptom | Likely cause | Fix |
|---------|-------------|-----|
| Reconcile called at >10/s for one object with no changes | Reconciler writes an unconditional `r.Update()` on every pass, which triggers a Watch event, which triggers another reconcile | Add a semantic equality check before every write; return early if state is already desired |
| Controller panic on startup with "no kind registered for type" | CRD type not added to the runtime.Scheme before Manager.Start() | Call `websitev1.AddToScheme(scheme)` before `ctrl.NewManager(..., ctrl.Options{Scheme: scheme})` |
| Reconcile never called after creating a CR | CRD not applied to the cluster, or type not registered with `For()` in `SetupWithManager` | Apply the CRD: `kubectl apply -f config/crd/bases/`; verify `.For(&websitev1.Website{})` in controller setup |
| `r.Get()` returns stale data right after `r.Create()` in the same reconcile call | Informer cache hasn't received the Watch event from the API server yet | Never read-after-write in the same reconcile; return after each write and let the next reconcile read fresh state |
| Object stuck in a state with no log output | Reconcile goroutine is blocked (deadlock, slow external call without timeout) | Add `context.WithTimeout` around all external calls; check `controller_runtime_reconcile_time_seconds` metric for unusually long calls |

---

## Checkpoint

**1. What is the difference between the declarative and imperative models? Give a concrete example of each.**

Imperative: you issue commands that the system executes once (`kubectl scale`). If the command fails or the system state drifts later, nothing corrects it. Declarative: you express the desired end state (`spec.replicas: 3`) and the system continuously ensures reality matches that declaration. The declarative model self-heals — a crashing pod is replaced without any human action.

**2. Define "desired state" and "observed state" in the context of a Website operator. What is the controller's job?**

Desired state is whatever the Website CR's spec declares: replicas count, URL, etc. Observed state is what's actually running in the cluster: the existing Deployment's replica count, the Service's port configuration. The controller's job is to detect the gap between the two and act to close it — by creating, patching, or deleting child resources.

**3. What does "level-triggered" mean? Why is it the right model for a controller that must survive crashes?**

Level-triggered means the controller acts on current state, not on the event that caused the trigger. A crash recovery re-queues all existing objects, and the reconcile runs against whatever state they're in now — it doesn't need to replay a sequence of historical events. If the system missed events while crashed, it recovers naturally on restart because it checks state directly.

**4. Write the four possible `ctrl.Result` return values and describe when to use each.**

`ctrl.Result{}, nil`: success, wait for the next Watch event. `ctrl.Result{RequeueAfter: 30*time.Second}, nil`: poll pattern — waiting on something that won't generate a Watch event. `ctrl.Result{}, err`: failure, exponential back-off retry via the work queue. `ctrl.Result{Requeue: true}, nil`: immediate requeue — avoid in success paths, creates a hot loop.

**5. What is idempotency in a reconciler? What is the production-safe pattern for ensuring a child resource exists without duplicating it?**

Idempotency means calling Reconcile N times produces the same result as calling it once. The safe pattern: use `controllerutil.CreateOrUpdate` with a mutate func that unconditionally sets all desired fields. This handles both create and update with a single call, and calling it multiple times in the same state is a no-op.

**6. What is the control theory analogy for a Kubernetes controller? Map each control theory component to its Kubernetes equivalent.**

Setpoint → spec (desired state). Process variable → status (observed state). Controller → reconciler. Sensor → informer cache (reads current cluster state). Actuator → r.Create/r.Patch/r.Delete (writes to the cluster). The feedback loop is: measure current state → compute error (gap) → apply correction → repeat.

**7. In the full reconcile shape shown, why is DeletionTimestamp checked BEFORE adding the finalizer?**

If you check DeletionTimestamp *after* adding the finalizer, you might add a finalizer to an object that is already being deleted. This is a no-op at best and a deadlock at worst: the object has DeletionTimestamp set (deletion is in progress), you add a finalizer, the API server must now wait for the finalizer to be removed, but your cleanup code may not handle the DeletionTimestamp correctly if it was added mid-deletion. The correct order: check deletion first; only add the finalizer to objects that are NOT being deleted.

➡ Next up: **CRDs and the API Machinery** — defining custom resource types with OpenAPI v3 validation.
