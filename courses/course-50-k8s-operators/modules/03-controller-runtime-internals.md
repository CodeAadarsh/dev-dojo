# Controller-Runtime Internals

An SAP internal operator managing tenant-scoped resources started logging 50 reconciles per second for a single object — a feedback loop burning CPU and hammering the API server with spurious patch calls. The root cause was not obvious from the reconciler code alone; it required understanding exactly how controller-runtime routes events from the API server to reconcile calls, when the work queue deduplicates, and when the informer cache produces stale reads that cause the loop. This module opens the black box.

---

## 1. The Architecture

```
kube-apiserver (etcd)
       │
       │  Watch (long-lived HTTP/2 streaming response)
       ▼
 SharedIndexInformer
  ├── in-memory cache (thread-safe, indexed by namespace/name)
  │       ↑
  │   populated by List on start, updated by Watch events
  │
  └── event callbacks (OnAdd, OnUpdate, OnDelete)
            │
            ▼
   EventHandler (controller-runtime) ──► RateLimitingWorkQueue
                                               │
                                               │  dedup + rate-limit
                                               ▼
                                    reconcile goroutine(s)
                                        │
                                        ▼
                                  Reconciler.Reconcile(ctx, req)
                                  (req = types.NamespacedName only;
                                   not the event delta)
```

Three things to notice:
1. `Reconcile` receives a **name and namespace**, not the object or the diff. It is the reconciler's job to fetch current state.
2. The work queue is **deduplicated**: N rapid changes to the same object produce 1 reconcile, not N.
3. `r.Get` reads from the **in-memory cache**, not the API server. Writes go directly to the API server. These two paths are eventually consistent with each other.

---

## 2. SharedIndexInformer

`client-go`'s `SharedIndexInformer` is the foundational piece. Controller-runtime wraps it, but understanding it explains the cache model:

**Start sequence:**
1. `List` all existing objects of the watched type from the API server. Seed the cache.
2. Begin a `Watch` (HTTP/2 streaming call). Each new event (ADD/UPDATE/DELETE) updates the cache and fires callbacks.
3. If the watch connection drops, re-establish it and re-sync (re-list + re-watch).

**On re-sync:** all objects are re-processed (a synthetic UPDATE event is generated for each). Your reconcile must be idempotent — a re-sync is indistinguishable from a real update.

**Multiple controllers sharing one informer:** the "Shared" in `SharedIndexInformer` means multiple controllers watching the same type (e.g., multiple controllers watching Pods) share one watch connection to the API server. The `Manager` manages this sharing automatically.

```go
// You never create informers directly with controller-runtime.
// The Manager creates and manages them when you call For() and Owns().
// But understanding the informer explains why these behaviors exist:
//
//   - r.Get()/r.List() return cache data, not API server data
//   - reconcile is called for every object on startup (re-sync)
//   - reconcile may be called multiple times without any change
```

---

## 3. The Work Queue

The `RateLimitingWorkQueue` (from `k8s.io/client-go/util/workqueue`) has three key properties:

**Deduplication via the "processing" set:**
When an item is added to the queue, it checks if that key (namespace/name) is already waiting. If yes, it does not add a second copy. The result: 100 rapid updates to `dojo-operators/my-website` produce exactly 1 reconcile call, against the latest state.

```
Time:  t0   t1   t2   t3   t4   t5   t6
Event: ADD  UPD  UPD  UPD  UPD  ...  reconcile runs (sees state at t5, not t0-t4)
Queue: [my-website]  (only one item despite 5 events)
```

**Rate limiting with exponential backoff:**
When a reconcile returns an error, the item is re-added to the queue with a delay. Default: base 5ms, max 1000s, with jitter. A controller that consistently errors does not hammer the API server — the backoff absorbs the load.

**Work queue key type:**
The key is `types.NamespacedName` (or just the name for cluster-scoped resources). The object itself is never stored in the queue — always fetch it fresh from the cache on each reconcile.

```go
// What controller-runtime does internally (simplified):
func (r *baseReconciler) handleEvent(obj runtime.Object) {
    key := types.NamespacedName{
        Namespace: obj.GetNamespace(),
        Name:      obj.GetName(),
    }
    r.queue.AddRateLimited(key) // adds with dedup; backed-off if recently errored
}

// Your reconciler receives:
func (r *WebsiteReconciler) Reconcile(ctx context.Context, req ctrl.Request) (ctrl.Result, error) {
    // req.NamespacedName is the only thing the queue passed.
    // Fetch the CURRENT object — never use a cached copy from the event.
    var website websitev1.Website
    if err := r.Get(ctx, req.NamespacedName, &website); err != nil {
        return ctrl.Result{}, client.IgnoreNotFound(err)
    }
    // ...
}
```

---

## 4. The Manager

`ctrl.Manager` is the process-level container. It owns:
- The shared informer cache (one per scheme GVK)
- The webhook server (if webhooks are registered)
- Leader election (via a Lease resource)
- Health and readiness check endpoints
- Prometheus metrics endpoint

```go
import (
    ctrl "sigs.k8s.io/controller-runtime"
    "sigs.k8s.io/controller-runtime/pkg/cache"
    "k8s.io/apimachinery/pkg/runtime"
    websitev1 "github.com/dojo/website-operator/api/v1"
    appsv1 "k8s.io/api/apps/v1"
    corev1 "k8s.io/api/core/v1"
)

scheme := runtime.NewScheme()
_ = websitev1.AddToScheme(scheme)
_ = appsv1.AddToScheme(scheme)
_ = corev1.AddToScheme(scheme)

mgr, err := ctrl.NewManager(ctrl.GetConfigOrDie(), ctrl.Options{
    Scheme:                 scheme,
    MetricsBindAddress:     ":8080",
    HealthProbeBindAddress: ":8081",
    LeaderElection:         true,
    LeaderElectionID:       "website-operator.dojo.io",
    // Restrict cache to specific namespaces (optional — omit for cluster-wide)
    Cache: cache.Options{
        DefaultNamespaces: map[string]cache.Config{
            "dojo-operators": {},
        },
    },
})
if err != nil {
    return fmt.Errorf("new manager: %w", err)
}
```

The Manager does not start watching anything until you register controllers. It starts watching when you call `mgr.Start()` (which blocks until context cancellation).

---

## 5. Event Handlers and Predicates

By default, every change to a watched object enqueues a reconcile. For high-frequency objects (Pods, Endpoints), this is too noisy — you want to filter.

**Predicates** are filters applied to events before they reach the work queue:

```go
import (
    "sigs.k8s.io/controller-runtime/pkg/predicate"
    "sigs.k8s.io/controller-runtime/pkg/event"
)

// GenerationChangedPredicate: only enqueue on spec changes (not status or annotation updates)
// Use for CRDs that have a status subresource — status writes increment resourceVersion
// but NOT generation, so this predicate correctly ignores them.
generationPred := predicate.GenerationChangedPredicate{}

// Custom predicate: only enqueue Websites with replicas > 1
highReplicaPred := predicate.NewPredicateFuncs(func(obj client.Object) bool {
    website, ok := obj.(*websitev1.Website)
    if !ok {
        return true
    }
    return website.Spec.Replicas > 1
})

// Combine predicates: both must match
combinedPred := predicate.And(generationPred, highReplicaPred)

// Wire in controller setup:
err = ctrl.NewControllerManagedBy(mgr).
    For(&websitev1.Website{}, builder.WithPredicates(generationPred)).
    Owns(&appsv1.Deployment{}).
    WithEventFilter(combinedPred).
    Complete(&WebsiteReconciler{
        Client: mgr.GetClient(),
        Scheme: mgr.GetScheme(),
    })
```

**`GenerationChangedPredicate` is the most important predicate.** Without it, every status update (from `r.Status().Update()`) generates a Watch event, which enqueues a reconcile, which calls `r.Status().Update()`, which generates another Watch event — the feedback loop. With `GenerationChangedPredicate` on the primary resource, status updates (which don't increment generation) are ignored.

---

## 6. Wiring Watches: For, Owns, Watches

```go
ctrl.NewControllerManagedBy(mgr).
    // Primary resource: enqueue Website when it changes
    For(&websitev1.Website{}).

    // Secondary resources: when an OWNED Deployment changes,
    // find its ownerReference → enqueue the parent Website
    Owns(&appsv1.Deployment{}).
    Owns(&corev1.Service{}).

    // Watches with custom handler: watch ConfigMaps and enqueue
    // the Website that "depends on" them (you define the mapping)
    Watches(
        &corev1.ConfigMap{},
        handler.EnqueueRequestsFromMapFunc(r.configMapToWebsite),
        builder.WithPredicates(predicate.ResourceVersionChangedPredicate{}),
    ).

    Complete(r)
```

`Owns()` requires that the owned objects have an `ownerReference` pointing to the Website with `controller: true`. Without the owner reference, Deployment changes do not trigger Website reconciles — a manual Deployment edit is never self-healed.

```go
// handler function: given a ConfigMap, return the Websites that need reconciling
func (r *WebsiteReconciler) configMapToWebsite(ctx context.Context, obj client.Object) []reconcile.Request {
    cm, ok := obj.(*corev1.ConfigMap)
    if !ok {
        return nil
    }
    // Look up which Websites reference this ConfigMap by name
    websiteList := &websitev1.WebsiteList{}
    if err := r.List(ctx, websiteList, client.InNamespace(cm.Namespace)); err != nil {
        return nil
    }
    var reqs []reconcile.Request
    for _, w := range websiteList.Items {
        if w.Spec.ConfigMapName == cm.Name {
            reqs = append(reqs, reconcile.Request{
                NamespacedName: types.NamespacedName{Name: w.Name, Namespace: w.Namespace},
            })
        }
    }
    return reqs
}
```

---

## 7. The Client: Cached vs Direct Reads

The `client.Client` embedded in your reconciler routes operations differently:

```
r.Get() / r.List()          ──► informer cache (in-memory, eventually consistent)
r.Create() / r.Update()     ──► API server (immediately durable)
r.Patch() / r.Delete()      ──► API server (immediately durable)
r.Status().Update()         ──► API server /status subresource (immediately durable)
mgr.GetAPIReader().Get()    ──► API server directly (bypasses cache, use sparingly)
```

**The cache coherence trap:**

```go
// WRONG: read-after-write in the same reconcile call
deploy := buildDeployment(&website)
if err := r.Create(ctx, deploy); err != nil {
    return ctrl.Result{}, err
}
// At this point: r.Create succeeded, the object exists in etcd.
// BUT the informer Watch event has NOT arrived yet — it's in flight.
// r.Get may return NotFound or the pre-creation state from cache.
var check appsv1.Deployment
r.Get(ctx, types.NamespacedName{Name: deploy.Name, Namespace: deploy.Namespace}, &check)
// ^ may fail with NotFound even though the object was just created
```

The correct pattern: **return after each write**. The creation generates a Watch event, which triggers a fresh reconcile, by which time the cache is consistent.

```go
// CORRECT: return after create; next reconcile sees the created object
if apierrors.IsNotFound(err) {
    return ctrl.Result{}, r.Create(ctx, buildDeployment(&website))
    // return here — do NOT proceed to read the deployment back
}
```

The only legitimate use of `mgr.GetAPIReader()` (direct API server read) is when you explicitly need consistency: e.g., reading a Secret during initialization before the cache is seeded, or validating a resource in a webhook where you must not use a potentially-stale cache.

---

## 8. Diagnosing the Hot Reconcile Loop

The most common production incident with custom operators:

```
Symptom: controller_runtime_reconcile_total{controller="website"} climbs at 20/s
         for a single object, with result="success"

Root cause options:
1. r.Update() on spec fields (not status) on every reconcile
   → triggers Watch event → triggers reconcile → triggers r.Update() → ...

2. r.Status().Update() without semantic equality check
   → Every reconcile writes status even when nothing changed
   → Status update bumps resourceVersion → Watch event → reconcile
   → If predicate is GenerationChangedPredicate, status updates are filtered OUT
   → If predicate is ResourceVersionChangedPredicate (or no predicate), hot loop

3. Returning ctrl.Result{Requeue: true} unconditionally in a success path
```

Detecting it:

```bash
# watch reconcile rate per controller
kubectl -n dojo-operators port-forward svc/website-operator-metrics 8080:8080
# in another terminal:
watch -n1 'curl -s localhost:8080/metrics | grep controller_runtime_reconcile_total'
```

Fixing option 2 (most common):

```go
func (r *WebsiteReconciler) updateStatus(ctx context.Context, website *websitev1.Website) error {
    // Build desired status
    desired := buildDesiredStatus(website, ...)

    // Only write if different — prevents the feedback loop
    if statusEqual(website.Status, desired) {
        return nil
    }

    patch := client.MergeFrom(website.DeepCopy())
    website.Status = desired
    return r.Status().Patch(ctx, website, patch)
}
```

---

## Debugging

| Symptom | Likely cause | Fix |
|---------|-------------|-----|
| Reconcile called at 10–50/s for one object with no external changes | Status update or spec patch on every reconcile (write triggers Watch event) | Add equality check before every write; switch from `r.Update` to `r.Status().Patch`; add `GenerationChangedPredicate` |
| `r.Get()` returns NotFound immediately after `r.Create()` | Informer cache hasn't received the Watch event from the API server | Return after each write; never read-after-write in the same reconcile |
| `r.List()` returns fewer objects than expected | Cache is scoped to specific namespaces via `cache.DefaultNamespaces`; objects in other namespaces are not cached | Either expand the namespace cache scope, or use `mgr.GetAPIReader().List()` for a direct read |
| Reconcile never triggered when a child Deployment is manually deleted | `Owns(&appsv1.Deployment{})` missing, OR Deployment lacks an `ownerReference` with `controller: true` | Add `Owns()` to the controller setup; ensure `controllerutil.SetControllerReference` is called when creating the Deployment |
| Controller backoff: logs show "Reconciler error" with exponential delays | Reconcile is returning non-nil errors repeatedly | Check the specific error; fix the underlying issue; if transient (external API down), add timeout + retry logic inside Reconcile |
| "no informer found for resource" error on startup | Trying to watch a resource type whose Go type is not in the scheme | Register the type with `AddToScheme` before creating the Manager |

---

## Checkpoint

**1. What is a SharedIndexInformer and what does it do on startup?**

A SharedIndexInformer maintains a local in-memory cache of Kubernetes objects backed by a long-running Watch. On startup it performs a full List to seed the cache, then opens a Watch stream for deltas. If the watch drops, it re-lists and re-watches. Multiple controllers watching the same type share one informer (hence "Shared"), reducing watch connections to the API server.

**2. What does the work queue's deduplication property mean for your reconcile implementation?**

If the same object changes 50 times before the first reconcile runs, the queue holds only one entry, and the reconcile sees the latest state. Your reconcile must not assume it was called once per change — it may be called once for many changes, or many times for the same state (on restart). This forces idempotency.

**3. Why does `r.Get()` immediately after `r.Create()` in the same reconcile call potentially return NotFound?**

`r.Create()` goes to the API server and succeeds. But `r.Get()` reads from the local informer cache. The cache is updated asynchronously when the Watch event (from the creation) arrives. In the time between `r.Create()` returning and the Watch event arriving, the cache does not yet know about the object. The fix: return after each write; the Watch event triggers a new reconcile where the cache is consistent.

**4. What is `GenerationChangedPredicate` and when should you use it?**

It filters events so that only changes that increment `.metadata.generation` trigger a reconcile. For CRDs with a status subresource, spec changes increment generation; status writes do not. Without this predicate, every `r.Status().Update()` call generates a Watch event that triggers another reconcile that calls `r.Status().Update()` — a hot loop. Add this predicate to the primary `For()` watch.

**5. What does `Owns(&appsv1.Deployment{})` do, and what must be true for it to work?**

It tells controller-runtime: "when a Deployment changes, find its owner Website via the ownerReference and enqueue that Website for reconcile." The owned Deployment must have an ownerReference with `controller: true` and the UID/name of the parent Website. `controllerutil.SetControllerReference(website, deployment, scheme)` sets this correctly. Without it, manual Deployment changes are never self-healed.

**6. When would you use `mgr.GetAPIReader()` instead of `r.Get()`?**

When you explicitly need a strongly-consistent read that bypasses the informer cache. Use cases: reading a Secret during startup before the cache is seeded; validating a resource in an admission webhook where stale cache data would cause incorrect decisions. Use it sparingly — every call goes to the API server and bypasses the deduplication/caching layer.

**7. Describe the feedback loop that causes a hot reconcile. What three code patterns cause it?**

Pattern 1: calling `r.Update()` on spec/metadata unconditionally every reconcile — the write bumps `resourceVersion`, generating a Watch event, which enqueues another reconcile. Pattern 2: calling `r.Status().Update()` without checking if status changed — same loop via the status path (unless `GenerationChangedPredicate` filters status changes). Pattern 3: returning `ctrl.Result{Requeue: true}` unconditionally — directly enqueues the next reconcile without any delay.

➡ Next up: **Writing a Reconciler** — kubebuilder scaffolding, the full Reconcile function, and server-side apply.
