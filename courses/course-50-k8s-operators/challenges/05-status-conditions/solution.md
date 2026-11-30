# Solution: Status Conditions

## Complete updateStatus Implementation

```go
import (
    apimeta "k8s.io/apimachinery/pkg/api/meta"
)

func (r *WebsiteReconciler) updateStatus(ctx context.Context, website *Website) error {
    deploy := &appsv1.Deployment{}
    err := r.Get(ctx, types.NamespacedName{Name: website.Name, Namespace: website.Namespace}, deploy)

    if apierrors.IsNotFound(err) {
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
        website.Status.ReadyReplicas = deploy.Status.ReadyReplicas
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
    }

    website.Status.ObservedGeneration = website.Generation
    return r.Status().Update(ctx, website)
}
```

Add `fmt` to imports if not already present.
