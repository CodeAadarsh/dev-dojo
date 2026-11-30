# Solution: Finalizer Cleanup

## Complete Implementation

### Reconcile function additions:

```go
func (r *WebsiteReconciler) Reconcile(ctx context.Context, req ctrl.Request) (ctrl.Result, error) {
    var website Website
    if err := r.Get(ctx, req.NamespacedName, &website); err != nil {
        return ctrl.Result{}, client.IgnoreNotFound(err)
    }

    // Check DeletionTimestamp FIRST — before adding any finalizer.
    if !website.DeletionTimestamp.IsZero() {
        return r.handleDeletion(ctx, &website)
    }

    // Add finalizer to live objects.
    if !controllerutil.ContainsFinalizer(&website, WebsiteFinalizer) {
        controllerutil.AddFinalizer(&website, WebsiteFinalizer)
        return ctrl.Result{}, r.Update(ctx, &website)
    }

    return ctrl.Result{}, r.ensureRegistry(ctx, &website)
}
```

### handleDeletion:

```go
func (r *WebsiteReconciler) handleDeletion(ctx context.Context, website *Website) (ctrl.Result, error) {
    if !controllerutil.ContainsFinalizer(website, WebsiteFinalizer) {
        // Finalizer already removed — nothing to do.
        return ctrl.Result{}, nil
    }

    // Run cleanup. Idempotent: calling twice must not error.
    if err := r.cleanupRegistry(ctx, website); err != nil {
        // Cleanup failed — return error so work queue backs off and retries.
        // The object stays in Terminating. This is correct: we cannot remove
        // the finalizer until cleanup succeeds.
        return ctrl.Result{}, fmt.Errorf("cleanup registry: %w", err)
    }

    // Cleanup succeeded. NOW remove the finalizer.
    controllerutil.RemoveFinalizer(website, WebsiteFinalizer)
    return ctrl.Result{}, r.Update(ctx, website)
}
```

## Why the Order Matters

The test `TestHidden_CleanupIdempotent` specifically checks that `cleanupRegistry` tolerates "registry not found." The `cleanupRegistry` implementation already handles this:

```go
func (r *WebsiteReconciler) cleanupRegistry(ctx context.Context, website *Website) error {
    // ...
    if apierrors.IsNotFound(err) {
        return nil  // already gone — idempotent success
    }
    // ...
}
```

This is essential because:
1. The first cleanup attempt may delete the ConfigMap successfully, then `r.Update` to remove the finalizer may fail (e.g., network blip).
2. The next retry calls `handleDeletion` again.
3. `cleanupRegistry` is called again and returns nil (not found = success).
4. `RemoveFinalizer` + `Update` succeeds.
5. Object deleted.

Without the idempotency, the second call to `cleanupRegistry` would error with "not found" and the object would be permanently stuck.
