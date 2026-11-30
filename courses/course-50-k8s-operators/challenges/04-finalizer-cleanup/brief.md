# Finalizer Cleanup

A platform team's Website operator registered each Website's domain in a central DNS registry (a ConfigMap-based store) on creation. No cleanup logic existed. After 6 months of active use:

- 3,000+ stale registry entries remained from deleted Websites
- 47 entries pointed to recycled IPs now serving different tenants
- 3 of those caused routing conflicts that brought down unrelated services

The fix is a finalizer. The first implementation had a different problem: the cleanup function called a DNS API that went down for maintenance. All 847 Website objects in production entered `Terminating` and stayed there for 4 hours until the API recovered.

This challenge teaches both: how to implement the finalizer correctly, and how to avoid the deadlock trap by writing idempotent, timeout-aware cleanup.

## Context

`setup.sh` creates a Go project with:
- `website_types.go` — the Website type (do not modify)
- `reconciler.go` — stub with the finalizer constant, `ensureRegistry`, and `cleanupRegistry` already implemented. The `Reconcile` function and `handleDeletion` have `panic("implement me")` or TODO comments.

The registry is simulated as a ConfigMap named `website-{name}-registry` in `dojo-operators`.

## Mission

Implement these functions in `reconciler.go`:

### In `Reconcile(ctx, req)`
1. Fetch the Website. Return nil if not found.
2. **Check `DeletionTimestamp` FIRST** — before the finalizer check. If non-zero, call `r.handleDeletion(ctx, &website)`.
3. If finalizer absent AND object is not being deleted, add finalizer + `r.Update` + return.
4. Otherwise call `r.ensureRegistry(ctx, &website)`.

### `handleDeletion(ctx, website)`:
1. If finalizer not present, return nil (cleanup already done).
2. Call `r.cleanupRegistry(ctx, website)`. On error, return the error (triggering retry with backoff).
3. After successful cleanup: `controllerutil.RemoveFinalizer(website, WebsiteFinalizer)`.
4. Return `ctrl.Result{}, r.Update(ctx, website)`.

## The "Remove Finalizer Last" Rule

```
WRONG order (causes permanent leak if cleanup fails):
  RemoveFinalizer(website)   → website disappears from API (finalizers=[])
  r.Update(ctx, website)     → API server deletes the object
  cleanupRegistry(ctx)       → registry never cleaned up (object is gone)

CORRECT order:
  cleanupRegistry(ctx) → error? return error (object stays in Terminating, retry later)
  RemoveFinalizer(website)   → only if cleanup succeeded
  r.Update(ctx, website)     → API server now finalizes the deletion
```

## Verify Checks

`verify.sh` ships hidden tests and runs `go test ./...`:

| Test | Scenario | Expected |
|------|----------|----------|
| `TestHidden_RegistryCreatedOnReconcile` | Create Website → reconcile twice | Registry ConfigMap exists |
| `TestHidden_CleanupOnDeletion` | Website with finalizer + registry + DeletionTimestamp set → reconcile | Registry gone, finalizer removed |
| `TestHidden_CleanupIdempotent` | Website being deleted, registry was never created → reconcile | No error (cleanupRegistry is idempotent) |

## Key Pattern: Checking DeletionTimestamp Before Adding Finalizer

```go
// ALWAYS check deletion FIRST:
if !website.DeletionTimestamp.IsZero() {
    return r.handleDeletion(ctx, &website)
}
// THEN check/add finalizer for live objects:
if !controllerutil.ContainsFinalizer(&website, WebsiteFinalizer) {
    controllerutil.AddFinalizer(&website, WebsiteFinalizer)
    return ctrl.Result{}, r.Update(ctx, &website)
}
```

If you check the finalizer first (the wrong order), you might add a finalizer to an object that's being deleted — adding to a deleting object is at best a no-op and at worst confuses your own cleanup logic.

## Prerequisites

```bash
cd ~/.kube-dojo-work/course-50/04-finalizer-cleanup
go mod tidy
go test ./...
```

## Verify

```bash
bash courses/course-50-k8s-operators/challenges/04-finalizer-cleanup/verify.sh
```
