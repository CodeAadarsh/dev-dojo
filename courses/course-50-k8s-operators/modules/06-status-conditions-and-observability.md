# Status, Conditions, and Observability

The CloudNativePG operator exposes 15+ conditions on its `Cluster` CRD — `Ready`, `Continuous Archiving`, `Backup In Progress`, `Instance Healthy` — each with the standard `type/status/reason/message/lastTransitionTime` structure. SREs can write `kubectl wait --for=condition=Ready cluster my-pg --timeout=5m` in CI pipelines. Alerting rules query `kube_customresource_status_condition` exported by kube-state-metrics. All of this is possible because the operator follows the standard conditions pattern precisely. Deviating from it (custom string fields, non-standard status structures) breaks every tool that depends on the convention.

---

## 1. The Status Subresource

Recap from module 02: the `+kubebuilder:subresource:status` marker enables a separate write path for status. Without it, `kubectl apply` can overwrite your status fields. The practical rule: **status is owned by the controller; spec is owned by the user**.

Every status write goes through `r.Status().Update()` or `r.Status().Patch()`. Never `r.Update()` for status changes.

```
User writes:   kubectl apply -f website.yaml  →  API server  →  spec written
Controller:    r.Status().Patch(ctx, w, p)    →  /apis/.../websites/name/status  →  status written
```

The two paths are RBAC-separated. Users need `update websites` permission. Controllers need `update websites/status` permission.

---

## 2. The Standard Conditions Pattern

`[]metav1.Condition` is the standard from `k8s.io/apimachinery/pkg/apis/meta/v1`. It is not a convention specific to one project — it is what `kubectl wait --for=condition=...` reads, what kube-state-metrics exports, what ArgoCD reads to determine sync health.

```go
type Condition struct {
    // Type identifies the condition. Use PascalCase. Standard types: Ready, Available, Progressing, Degraded.
    Type string `json:"type"`

    // Status is True, False, or Unknown.
    Status ConditionStatus `json:"status"`

    // ObservedGeneration is .metadata.generation when this condition was set.
    // If condition.observedGeneration < .metadata.generation, the condition is stale.
    ObservedGeneration int64 `json:"observedGeneration,omitempty"`

    // LastTransitionTime is set ONLY when Status changes — not on every reconcile.
    // Using meta.SetStatusCondition() handles this correctly.
    LastTransitionTime Time `json:"lastTransitionTime"`

    // Reason is a CamelCase word (no spaces). Machine-readable. Examples: Reconciled, Degraded, Pending.
    Reason string `json:"reason"`

    // Message is a human-readable sentence. Can include variable data.
    Message string `json:"message"`
}
```

Standard condition types for controllers:

| Type | Meaning |
|------|---------|
| `Ready` | The resource is fully operational |
| `Available` | The resource is available to serve requests (may differ from Ready) |
| `Progressing` | The resource is in the process of being updated |
| `Degraded` | The resource has fewer capabilities than desired |

---

## 3. Using meta.SetStatusCondition

**Never set `LastTransitionTime` manually** in a reconcile loop. Setting it on every reconcile produces false "transitions" in the event history and breaks monitoring tools that alert on condition flapping.

`meta.SetStatusCondition` from `k8s.io/apimachinery/pkg/api/meta` handles this correctly:

```go
import (
    apimeta "k8s.io/apimachinery/pkg/api/meta"
    metav1 "k8s.io/apimachinery/pkg/apis/meta/v1"
)

// updateStatus sets the Ready condition and observedGeneration on the Website.
func (r *WebsiteReconciler) updateStatus(ctx context.Context, website *websitev1.Website) error {
    // Fetch the current Deployment to determine actual replica state.
    deploy := &appsv1.Deployment{}
    err := r.Get(ctx, types.NamespacedName{Name: website.Name, Namespace: website.Namespace}, deploy)
    if apierrors.IsNotFound(err) {
        // Deployment not yet created (first reconcile hasn't run children yet).
        apimeta.SetStatusCondition(&website.Status.Conditions, metav1.Condition{
            Type:               "Ready",
            Status:             metav1.ConditionFalse,
            Reason:             "DeploymentNotFound",
            Message:            "Deployment has not been created yet",
            ObservedGeneration: website.Generation,
        })
    } else if err != nil {
        return fmt.Errorf("get deployment for status: %w", err)
    } else {
        readyReplicas := deploy.Status.ReadyReplicas
        desiredReplicas := website.Spec.Replicas

        if readyReplicas >= desiredReplicas {
            apimeta.SetStatusCondition(&website.Status.Conditions, metav1.Condition{
                Type:               "Ready",
                Status:             metav1.ConditionTrue,
                Reason:             "DeploymentReady",
                Message:            fmt.Sprintf("%d/%d replicas ready", readyReplicas, desiredReplicas),
                ObservedGeneration: website.Generation,
            })
        } else {
            apimeta.SetStatusCondition(&website.Status.Conditions, metav1.Condition{
                Type:               "Ready",
                Status:             metav1.ConditionFalse,
                Reason:             "DeploymentDegraded",
                Message:            fmt.Sprintf("only %d/%d replicas ready", readyReplicas, desiredReplicas),
                ObservedGeneration: website.Generation,
            })
        }
        website.Status.ReadyReplicas = readyReplicas
    }

    // observedGeneration MUST equal website.Generation when this reconcile was
    // triggered by the latest spec change.
    website.Status.ObservedGeneration = website.Generation

    // Patch — not Update — avoids overwriting spec fields under concurrent writes.
    patch := client.MergeFrom(website.DeepCopy())
    // Note: website was modified above (conditions, observedGeneration).
    // Flip: take the original, build the patch from the modified version.
    // Actually: capture before modifying, then patch after modifying.
    // Correct pattern below:
    return r.Status().Patch(ctx, website, patch)
}
```

**Correct patch pattern** (the above has a subtle bug — capture the before-state BEFORE modifying):

```go
func (r *WebsiteReconciler) updateStatus(ctx context.Context, website *websitev1.Website) error {
    // Capture the current state BEFORE any modifications.
    base := website.DeepCopy()

    // Build the new deployment, fetch state...
    deploy := &appsv1.Deployment{}
    if err := r.Get(ctx, types.NamespacedName{Name: website.Name, Namespace: website.Namespace}, deploy); err != nil {
        if !apierrors.IsNotFound(err) {
            return err
        }
    }

    // Modify the website object in-place (status fields only).
    website.Status.ObservedGeneration = website.Generation
    if deploy.Status.ReadyReplicas >= website.Spec.Replicas {
        apimeta.SetStatusCondition(&website.Status.Conditions, metav1.Condition{
            Type:               "Ready",
            Status:             metav1.ConditionTrue,
            Reason:             "DeploymentReady",
            Message:            fmt.Sprintf("%d/%d replicas ready", deploy.Status.ReadyReplicas, website.Spec.Replicas),
            ObservedGeneration: website.Generation,
        })
    } else {
        apimeta.SetStatusCondition(&website.Status.Conditions, metav1.Condition{
            Type:               "Ready",
            Status:             metav1.ConditionFalse,
            Reason:             "DeploymentDegraded",
            Message:            fmt.Sprintf("only %d/%d replicas ready", deploy.Status.ReadyReplicas, website.Spec.Replicas),
            ObservedGeneration: website.Generation,
        })
    }
    website.Status.ReadyReplicas = deploy.Status.ReadyReplicas

    // Patch from base (before) to website (after).
    patch := client.MergeFrom(base)
    return r.Status().Patch(ctx, website, patch)
}
```

---

## 4. observedGeneration

`.metadata.generation` is incremented by the API server on every spec change (not status changes, not annotation/label changes — only spec). `.status.observedGeneration` is set by the controller to the generation it last reconciled.

```
generation=1 (initial create)
controller reconciles → sets observedGeneration=1
                                │
user updates spec.replicas → generation=2
                                │
                        observedGeneration=1 (stale — controller hasn't seen gen=2 yet)
                                │
controller reconciles → sets observedGeneration=2 ✓
```

Tooling that respects `observedGeneration`:
- `kubectl wait --for=condition=Ready --for=jsonpath={.status.observedGeneration}=2`
- Argo CD health checks
- Helm hooks

If you don't set `observedGeneration`, tools cannot distinguish "controller has processed this spec version" from "controller is running but hasn't caught up yet." This causes false positives in health checks.

---

## 5. The Conditions State Machine

```
Create Website
      │
      ▼
Ready: Unknown
Reason: Initializing
      │
      ▼ first reconcile runs
      │
      ├──── Deployment created → Ready: False, Reason: DeploymentDegraded
      │     "0/N replicas ready"
      │
      │ pods come up
      │
      └──── ReadyReplicas >= DesiredReplicas → Ready: True, Reason: DeploymentReady
                                                "N/N replicas ready"
                                                     │
                                              user changes replicas
                                                     │
                                             Ready: False, Reason: DeploymentDegraded
                                             "M/N replicas ready"
                                                     │
                                              pods scale up
                                                     │
                                             Ready: True, Reason: DeploymentReady
```

---

## 6. Events

Kubernetes Events are lightweight audit log entries tied to a specific object. They appear in `kubectl describe website my-site` under `Events:`. They are stored in etcd with a short TTL (1 hour by default).

```go
// In your reconciler struct:
type WebsiteReconciler struct {
    client.Client
    Scheme   *runtime.Scheme
    Recorder record.EventRecorder // add this
}

// In SetupWithManager, wire the recorder:
func (r *WebsiteReconciler) SetupWithManager(mgr ctrl.Manager) error {
    r.Recorder = mgr.GetEventRecorderFor("website-controller")
    return ctrl.NewControllerManagedBy(mgr).
        For(&websitev1.Website{}).
        Owns(&appsv1.Deployment{}).
        Complete(r)
}

// In Reconcile, emit events on state transitions:
r.Recorder.Event(&website, corev1.EventTypeNormal, "Reconciled", "Deployment synced to desired state")

r.Recorder.Eventf(&website, corev1.EventTypeWarning, "ScaleBlocked",
    "cannot scale to %d: insufficient cluster resources", website.Spec.Replicas)
```

Rules for good events:
- Emit on **state transitions**, not on every reconcile pass. If `kubectl describe` shows 1000 events all saying "reconciled successfully", the events are noise.
- Use `EventTypeWarning` for conditions that an on-call person should notice.
- Keep messages concise — they appear in a 72-character-wide terminal column.
- The API server rate-limits events per object — if you emit too many, later ones are dropped.

---

## 7. Controller Metrics

Controller-runtime automatically exposes Prometheus metrics on `:8080/metrics`:

```
# Count of reconciles by controller and result (success/error)
controller_runtime_reconcile_total{controller="website",result="success"} 142
controller_runtime_reconcile_total{controller="website",result="error"} 3

# Reconcile duration histogram
controller_runtime_reconcile_time_seconds_bucket{controller="website",le="0.005"} 100
controller_runtime_reconcile_time_seconds_bucket{controller="website",le="0.1"} 140

# Work queue depth
controller_runtime_active_workers{controller="website"} 1
workqueue_depth{name="website"} 0
```

Recommended Prometheus alerts:

```yaml
# Alert: reconcile error rate >5% over 5 minutes
- alert: OperatorReconcileErrors
  expr: |
    rate(controller_runtime_reconcile_total{result="error"}[5m]) /
    rate(controller_runtime_reconcile_total[5m]) > 0.05
  for: 5m
  labels:
    severity: warning

# Alert: hot loop — reconcile rate >10/s for single controller
- alert: OperatorHotReconcileLoop
  expr: rate(controller_runtime_reconcile_total[1m]) > 10
  for: 2m
  labels:
    severity: critical
```

Custom metrics (add your own domain-specific counters):

```go
import (
    "github.com/prometheus/client_golang/prometheus"
    "sigs.k8s.io/controller-runtime/pkg/metrics"
)

var (
    websiteDeployments = prometheus.NewGauge(prometheus.GaugeOpts{
        Name: "website_operator_managed_deployments",
        Help: "Number of Deployments currently managed by the Website operator.",
    })
    websiteReconcileDuration = prometheus.NewHistogramVec(prometheus.HistogramOpts{
        Name:    "website_operator_reconcile_duration_seconds",
        Help:    "Duration of Website reconcile calls by phase.",
        Buckets: prometheus.DefBuckets,
    }, []string{"phase"})
)

func init() {
    // Register with the controller-runtime metrics registry (not prometheus.DefaultRegisterer)
    metrics.Registry.MustRegister(websiteDeployments, websiteReconcileDuration)
}
```

---

## 8. Structured Logging

```go
// Get a logger from context — includes controller name and request namespace/name
// automatically added by controller-runtime.
log := log.FromContext(ctx)

// Add consistent key-value pairs for this reconcile call.
log = log.WithValues("website", req.NamespacedName, "generation", website.Generation)

// Log with structured key-value pairs — NOT interpolated into the message.
log.Info("reconciling website", "replicas", website.Spec.Replicas)

// WRONG — breaks log querying (the value is baked into the string):
log.Info(fmt.Sprintf("reconciling website %s/%s replicas=%d", ...))

// Error logging:
log.Error(err, "failed to reconcile deployment", "deployment", deploy.Name)
```

The key-value pairs make logs queryable in LGTM/Loki:
```
{app="website-operator"} | logfmt | generation >= 5
```

---

## Debugging

| Symptom | Likely cause | Fix |
|---------|-------------|-----|
| `kubectl wait --for=condition=Ready website my-site` times out even though pods are running | observedGeneration not set, or conditions not updated after last spec change | Ensure `website.Status.ObservedGeneration = website.Generation` before every status patch; check conditions are being written |
| LastTransitionTime flapping on every reconcile | Setting LastTransitionTime manually in a loop instead of using `meta.SetStatusCondition` | Replace manual condition construction with `apimeta.SetStatusCondition(&website.Status.Conditions, cond)` — it only updates LastTransitionTime on actual status changes |
| Status is overwritten by `kubectl apply` | Missing `+kubebuilder:subresource:status` marker | Add marker, `make manifests`, apply updated CRD |
| Events not appearing in `kubectl describe` | Recorder not wired (Recorder field is nil) | In `SetupWithManager`, assign `r.Recorder = mgr.GetEventRecorderFor("website-controller")` |
| `controller_runtime_reconcile_total` metric missing in Prometheus | MetricsBindAddress not set in Manager options, or port not exposed in Deployment/Service | Set `MetricsBindAddress: ":8080"` in ctrl.Options; add port 8080 to the manager Pod spec and a Service |

---

## Checkpoint

**1. What does `meta.SetStatusCondition` do that setting the condition manually does not?**

`meta.SetStatusCondition` checks whether the condition's `Status` field has actually changed. If it has, it sets `LastTransitionTime` to now. If the status is the same as before, `LastTransitionTime` is preserved from the existing condition. Manual construction always sets a new `LastTransitionTime`, causing false "flapping" events in monitoring tools and confusing on-call engineers who see a condition transitioning every 30 seconds.

**2. What is `observedGeneration` and why must you set it?**

`observedGeneration` in status records which `.metadata.generation` the controller last reconciled. If `status.observedGeneration < metadata.generation`, the controller has not yet processed the latest spec change. Tools like `kubectl wait` and ArgoCD health checks use this to distinguish "currently healthy" from "controller hasn't processed the latest change yet." Without it, a user changes the spec and immediately queries the status — it looks healthy even though the controller hasn't acted on the new spec.

**3. When should you emit a Kubernetes Event, and when should you not?**

Emit events on state transitions: "deployment became ready," "replica scale failed due to resource pressure," "cleanup completed." Do not emit on every successful reconcile — this floods the Events list and makes `kubectl describe` useless. Use `EventTypeWarning` for conditions an on-call person should act on. The rate-limiting in the API server means excessive events get dropped anyway.

**4. What is the difference between `r.Status().Update()` and `r.Status().Patch()`?**

`r.Status().Update()` replaces the entire status subresource. If two reconciles run concurrently, one will fail with a conflict error. `r.Status().Patch()` with `client.MergeFrom(base)` sends only the diff (changed fields). It is conflict-resilient: if the status was updated by another process between your read and your patch, the merge patch applies cleanly. Prefer `Patch` in production reconcilers.

**5. What metric reveals a hot reconcile loop, and what threshold would you alert on?**

`controller_runtime_reconcile_total` by controller and result. Divide error+success count rates to get overall rate per second per controller. Alert when `rate(...[1m]) > 10` for more than 2 minutes — this indicates a feedback loop, not normal traffic. Also alert when error rate > 5% of total rate.

**6. Why is string interpolation into log messages (rather than structured key-value pairs) an antipattern?**

Interpolated strings make logs unsearchable by value. `log.Info(fmt.Sprintf("reconciling %s", name))` produces a different message per object — you cannot query `{message="reconciling"}` to find all reconciles. `log.Info("reconciling", "name", name)` keeps the message constant and makes the value a queryable field. In LGTM/Loki: `{app="operator"} | logfmt | name="my-site"`.

➡ Next up: **Admission Webhooks** — validating and mutating webhooks, cert management, and the webhook-down trap.
