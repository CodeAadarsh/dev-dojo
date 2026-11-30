# Solution: Reconcile Drift

## The Fix

Replace the `// TODO` section in `reconcileDeployment`:

```go
func (r *WebsiteReconciler) reconcileDeployment(ctx context.Context, website *Website) error {
    var existing appsv1.Deployment
    err := r.Get(ctx, types.NamespacedName{Name: website.Name, Namespace: website.Namespace}, &existing)
    if apierrors.IsNotFound(err) {
        replicas := website.Spec.Replicas
        deploy := &appsv1.Deployment{
            ObjectMeta: metav1.ObjectMeta{Name: website.Name, Namespace: website.Namespace},
            Spec: appsv1.DeploymentSpec{
                Replicas: &replicas,
                Selector: &metav1.LabelSelector{MatchLabels: map[string]string{"app": website.Name}},
                Template: corev1.PodTemplateSpec{
                    ObjectMeta: metav1.ObjectMeta{Labels: map[string]string{"app": website.Name}},
                    Spec:       corev1.PodSpec{Containers: []corev1.Container{{Name: "web", Image: "nginx:1.27-alpine"}}},
                },
            },
        }
        return r.Create(ctx, deploy)
    }
    if err != nil {
        return fmt.Errorf("get deployment: %w", err)
    }

    // Deployment exists. Check for drift and fix it.
    desired := website.Spec.Replicas
    if existing.Spec.Replicas != nil && *existing.Spec.Replicas == desired {
        return nil // already at desired state — no-op
    }

    // Drift detected: patch the existing Deployment to desired replicas.
    patch := client.MergeFrom(existing.DeepCopy())
    existing.Spec.Replicas = &desired
    return r.Patch(ctx, &existing, patch)
}
```

## Why `client.MergeFrom(existing.DeepCopy())`

The pattern:
1. `existing.DeepCopy()` captures the **current** state before any modifications.
2. Modify `existing.Spec.Replicas = &desired` (the before state is preserved in the DeepCopy).
3. `client.MergeFrom(before)` creates a JSON Merge Patch from `before → existing`.
4. `r.Patch(ctx, &existing, patch)` sends only the diff to the API server.

Using `r.Update()` instead would send the full object, which fails with a `Conflict` error if the `resourceVersion` has changed between our `r.Get()` and the `r.Update()`. `r.Patch()` is conflict-resilient.

## The Alternative: controllerutil.CreateOrUpdate

The idiomatic approach (which removes the need for explicit drift detection) is `controllerutil.CreateOrUpdate`:

```go
func (r *WebsiteReconciler) reconcileDeployment(ctx context.Context, website *Website) error {
    replicas := website.Spec.Replicas
    deploy := &appsv1.Deployment{
        ObjectMeta: metav1.ObjectMeta{Name: website.Name, Namespace: website.Namespace},
    }
    _, err := controllerutil.CreateOrUpdate(ctx, r.Client, deploy, func() error {
        // This mutate func is called for BOTH create and update.
        // Setting replicas unconditionally here fixes drift automatically.
        deploy.Spec.Replicas = &replicas
        // ... set other fields ...
        return nil
    })
    return err
}
```

The mutate func is called even when the Deployment already exists. Setting the desired state unconditionally means drift is always corrected. No explicit drift detection logic needed.
