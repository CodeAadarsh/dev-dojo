# Status Conditions

The team shipped a Website operator without any status or conditions on the CR. `kubectl get websites` showed only NAME and AGE. No way to know if the website was actually serving traffic. No way to `kubectl wait --for=condition=Ready`. ArgoCD marked every Website as "healthy" immediately because there were no conditions to evaluate. During a botched deployment, 12 Websites had their Deployments stuck in ImagePullBackOff for 20 minutes while the platform dashboards showed green.

The standard `metav1.Condition` pattern is not optional — it is what every tool in the Kubernetes ecosystem expects.

## Context

`setup.sh` creates a Go project where `updateStatus` returns `nil` without doing anything. The reconciler creates Deployments but never updates the Website's status. The hidden tests check that `Ready` condition and `observedGeneration` are set correctly.

## Mission

Implement `updateStatus(ctx, website)` in `reconciler.go`:

1. Fetch the Deployment (`r.Get` with `website.Name/Namespace`).
2. If not found: set `Ready: False, Reason: DeploymentNotFound`.
3. If `deploy.Status.ReadyReplicas >= website.Spec.Replicas`: set `Ready: True, Reason: DeploymentReady`.
4. Otherwise: set `Ready: False, Reason: DeploymentDegraded`.
5. Set `website.Status.ReadyReplicas = deploy.Status.ReadyReplicas`.
6. Set `website.Status.ObservedGeneration = website.Generation`.
7. Use `apimeta.SetStatusCondition(&website.Status.Conditions, cond)` — NOT manual construction.
8. Call `r.Status().Update(ctx, website)` to persist.

## Imports Needed

```go
import (
    apimeta "k8s.io/apimachinery/pkg/api/meta"
    metav1 "k8s.io/apimachinery/pkg/apis/meta/v1"
)

// Usage:
apimeta.SetStatusCondition(&website.Status.Conditions, metav1.Condition{
    Type:               "Ready",
    Status:             metav1.ConditionTrue,
    Reason:             "DeploymentReady",
    Message:            "all replicas ready",
    ObservedGeneration: website.Generation,
})
```

## Verify Checks

| Test | Scenario | Expected |
|------|----------|----------|
| `TestHidden_ReadyConditionTrue` | 1 desired, 1 ready → reconcile | Ready=True, observedGeneration=2 |
| `TestHidden_ReadyConditionFalse` | 3 desired, 1 ready → reconcile | Ready=False |

## Why `apimeta.SetStatusCondition` and NOT Manual Construction

If you manually construct a condition and set `LastTransitionTime = metav1.Now()` on every reconcile, the timestamp flaps every 30 seconds. Monitoring tools alert on "condition Ready has been flapping for 5 minutes." `kubectl describe` shows hundreds of condition transitions for a healthy resource.

`apimeta.SetStatusCondition` only updates `LastTransitionTime` when the `Status` field changes (True→False or False→True). For the same status on consecutive calls, it preserves the existing timestamp. This is the correct semantics.

## Verify

```bash
bash courses/course-50-k8s-operators/challenges/05-status-conditions/verify.sh
```
