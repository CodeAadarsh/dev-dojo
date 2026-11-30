# Finalizers and Deletion

A platform team's CI/CD operator registered pipeline namespaces in an internal service catalog on creation. When the namespace was deleted, the catalog entry was never removed — the cleanup function was never called. After six months: 3,000 stale catalog entries, some pointing to recycled tenant namespaces now belonging to different teams, causing pipeline routing errors. The fix was a finalizer. The first implementation had a different bug: the cleanup called an internal API that went down for maintenance, and every pipeline namespace in production stuck in `Terminating` for four hours. This module covers both failure modes and the patterns that prevent them.

---

## 1. The Deletion Lifecycle

When you run `kubectl delete website my-site`, the API server does NOT immediately delete the object from etcd. Instead:

```
kubectl delete website my-site
        │
        ▼
API server sets .metadata.deletionTimestamp (non-zero)
        │
        │  object still exists in etcd; still appears in kubectl get
        ▼
Controller sees DeletionTimestamp.IsZero() == false
        │
        ▼
Controller runs cleanup (external resource deletion, etc.)
        │
        ▼
Controller removes all finalizers from metadata.finalizers
        │
        │  when finalizers list is empty:
        ▼
API server deletes the object from etcd
        │
        ▼
Object disappears from kubectl get
```

The object is not deleted until ALL finalizers are removed. If a controller is down or its cleanup function keeps erroring, the object is permanently stuck.

```
State machine:

  Running ──────────────────────────────► DeletionTimestamp set
  (finalizers present)                    (object still in etcd)
         │                                        │
         │ DeletionTimestamp.IsZero() == true     │ DeletionTimestamp.IsZero() == false
         │                                        │
         ▼                                        ▼
  Normal reconcile                       Cleanup + RemoveFinalizer
                                                  │
                                         finalizers == [] ?
                                                  │ yes
                                                  ▼
                                         API server deletes object
```

---

## 2. Finalizers in Code

A finalizer is a string in `metadata.finalizers`. The convention is `<domain>/<name>`:

```go
const websiteFinalizer = "dojo.io/website-cleanup"
```

The pattern in `Reconcile`:

```go
func (r *WebsiteReconciler) Reconcile(ctx context.Context, req ctrl.Request) (ctrl.Result, error) {
    var website websitev1.Website
    if err := r.Get(ctx, req.NamespacedName, &website); err != nil {
        return ctrl.Result{}, client.IgnoreNotFound(err)
    }

    // Check DeletionTimestamp FIRST — before any finalizer logic.
    // Never add a finalizer to an object that is already being deleted.
    if !website.DeletionTimestamp.IsZero() {
        return r.handleDeletion(ctx, &website)
    }

    // Add finalizer to live objects only.
    if !controllerutil.ContainsFinalizer(&website, websiteFinalizer) {
        controllerutil.AddFinalizer(&website, websiteFinalizer)
        // Update the object to persist the finalizer.
        // Return immediately — the update triggers a Watch event → next reconcile
        // proceeds with the finalizer present.
        return ctrl.Result{}, r.Update(ctx, &website)
    }

    // Normal reconcile ...
    return ctrl.Result{}, nil
}
```

---

## 3. The handleDeletion Function

```go
func (r *WebsiteReconciler) handleDeletion(ctx context.Context, website *websitev1.Website) (ctrl.Result, error) {
    log := log.FromContext(ctx)

    if !controllerutil.ContainsFinalizer(website, websiteFinalizer) {
        // Finalizer already removed (or was never added). Nothing to do.
        // The API server will proceed with deletion once all finalizers are cleared.
        return ctrl.Result{}, nil
    }

    log.Info("running deletion cleanup", "website", website.Name)

    // Run cleanup. This MUST be idempotent — it may be called multiple times on retries.
    if err := r.cleanupExternalResources(ctx, website); err != nil {
        // Return error → work queue backs off → retry later.
        // The object stays in Terminating. That is correct behavior:
        // we tried to clean up and failed; we must not remove the finalizer yet.
        return ctrl.Result{}, fmt.Errorf("cleanup external resources: %w", err)
    }

    // Cleanup succeeded. NOW remove the finalizer — not before.
    controllerutil.RemoveFinalizer(website, websiteFinalizer)
    if err := r.Update(ctx, website); err != nil {
        return ctrl.Result{}, fmt.Errorf("remove finalizer: %w", err)
    }

    log.Info("cleanup complete, finalizer removed", "website", website.Name)
    return ctrl.Result{}, nil
}

// cleanupExternalResources removes the Website's entry from the DNS registry
// (simulated here as a ConfigMap). MUST be idempotent.
func (r *WebsiteReconciler) cleanupExternalResources(ctx context.Context, website *websitev1.Website) error {
    registryName := fmt.Sprintf("website-%s-registry", website.Name)
    cm := &corev1.ConfigMap{}
    err := r.Get(ctx, types.NamespacedName{Name: registryName, Namespace: website.Namespace}, cm)
    if apierrors.IsNotFound(err) {
        // Already gone — treat as success (idempotency).
        return nil
    }
    if err != nil {
        return fmt.Errorf("get registry configmap: %w", err)
    }
    return r.Delete(ctx, cm)
}
```

The rule: **cleanup must succeed before you remove the finalizer**. The order is:
1. Cleanup (may fail — return error, retry)
2. RemoveFinalizer (only after cleanup succeeds)
3. Update (persist the removal)

Reversing steps 1 and 2 — removing the finalizer before cleanup — means the object will disappear before cleanup runs, and you can never retry the cleanup.

---

## 4. Idempotent Cleanup

The cleanup function is called once per error retry. It must handle the case where it already did part of the work:

```go
// NON-idempotent — will fail on retry if the resource was partially deleted
func cleanup(ctx context.Context, website *websitev1.Website) error {
    if err := externalAPI.DeleteDNSEntry(website.Spec.URL); err != nil {
        return err // first call partially cleans up, second call fails because entry is gone
    }
    return nil
}

// Idempotent — tolerates "already gone" as success
func cleanup(ctx context.Context, website *websitev1.Website) error {
    err := externalAPI.DeleteDNSEntry(website.Spec.URL)
    if isNotFoundErr(err) {
        // Already deleted on a previous retry — not an error.
        return nil
    }
    return err
}
```

Also add a timeout to every external call in a cleanup function. If the external API is down, you want the reconcile to return an error (and back off) rather than blocking the reconcile goroutine indefinitely:

```go
func (r *WebsiteReconciler) cleanupExternalResources(ctx context.Context, website *websitev1.Website) error {
    cleanupCtx, cancel := context.WithTimeout(ctx, 5*time.Second)
    defer cancel()

    // All external calls use cleanupCtx — they time out in 5s rather than blocking forever.
    return r.dnsClient.DeleteEntry(cleanupCtx, website.Spec.URL)
}
```

---

## 5. The Deadlock Trap

The namespace-wedging deadlock is one of the most disruptive operator bugs. Here is how it happens:

1. Your operator registers a finalizer on Website objects.
2. The cleanup function calls an internal API that is down for maintenance.
3. `kubectl delete namespace dojo-operators` is issued.
4. The API server attempts to delete all resources in the namespace.
5. The Website objects have finalizers → they enter `Terminating`.
6. The cleanup keeps failing (API down) → finalizers are never removed.
7. The namespace cannot complete deletion until all resources inside are gone.
8. The namespace stays in `Terminating` permanently.

```bash
# Diagnostic commands:
kubectl get namespace dojo-operators -o jsonpath='{.status.phase}'
# Output: Terminating

kubectl get websites -n dojo-operators -o jsonpath='{range .items[*]}{.metadata.name}: {.metadata.finalizers}{"\n"}{end}'
# Output: my-site: [dojo.io/website-cleanup]
#         another-site: [dojo.io/website-cleanup]

kubectl describe website my-site -n dojo-operators
# Shows: DeletionTimestamp, Events with cleanup failure messages
```

**Force-recovery (last resort):**

```bash
# Remove the finalizer manually to unblock — cleanup will NOT run.
# Only do this if you have confirmed the external resource is already gone
# or you accept the resource will be leaked.
kubectl patch website my-site -n dojo-operators \
  -p '{"metadata":{"finalizers":[]}}' \
  --type=merge
```

After force-patching, the object disappears from etcd. The external resource is NOT cleaned up — you have accepted a leak. Document it.

**Prevention:**
- Add timeouts to all external calls in cleanup
- Make cleanup idempotent and tolerant of "not found" errors
- Test the cleanup function against a simulated unavailable external API
- Alert on namespaces stuck in `Terminating` for >5 minutes

---

## 6. Foreground vs Background Cascade

When you delete a parent object (without a finalizer), Kubernetes uses background cascading deletion by default: the parent is deleted immediately, and the garbage collector asynchronously deletes owned children.

Foreground cascading deletion reverses this: the parent gets a `foreground` finalizer (inserted by the GC controller), the GC first deletes all owned children, and only then removes the `foreground` finalizer to allow the parent to disappear.

```bash
# Background (default): parent disappears immediately, children GC'd async
kubectl delete website my-site

# Foreground: blocks until all owned Deployments/Services are gone
kubectl delete website my-site --cascade=foreground

# Orphan: delete the Website but leave the Deployment/Service running
kubectl delete website my-site --cascade=orphan
```

For your operator's child resources (Deployments, Services), you do not need to implement foreground deletion yourself — that is handled by the GC controller via `ownerReferences`. What you DO need to implement with finalizers is cleanup of resources that are NOT Kubernetes objects (external DNS, cloud Load Balancers, database schemas, etc.) or cross-namespace children.

---

## 7. Finalizer Best Practices

```
DO:
  - Use domain-namespaced finalizer strings: "dojo.io/cleanup"
  - Add the finalizer on first successful reconcile (not during deletion)
  - Check DeletionTimestamp BEFORE adding the finalizer
  - Make cleanup idempotent ("not found" == success)
  - Add a context.WithTimeout around all external calls in cleanup
  - Log what cleanup attempted before returning an error
  - Alert on objects stuck in Terminating for >N minutes

DON'T:
  - Remove the finalizer before cleanup succeeds
  - Add a finalizer to an object with non-zero DeletionTimestamp
  - Block indefinitely in cleanup (no timeout)
  - Use finalizers for in-cluster child resources that have ownerReferences (use GC instead)
  - Register multiple finalizers for the same cleanup concern (one is enough)
```

---

## Debugging

| Symptom | Likely cause | Fix |
|---------|-------------|-----|
| Namespace stuck in `Terminating` for >10 minutes | Objects inside have finalizers whose cleanup is failing | `kubectl get <crd> -n <ns> -o yaml` to see DeletionTimestamp + finalizers; fix the cleanup function or force-patch after confirming external cleanup |
| `kubectl delete website` hangs, ctrl-C, object still exists | Finalizer present, controller not running (not deployed) or controller has a bug in handleDeletion | Start the controller; check controller logs; if controller is broken, force-patch to remove finalizer |
| Finalizer added to object during deletion (never removed) | DeletionTimestamp check is AFTER the AddFinalizer check in Reconcile | Move the `if !DeletionTimestamp.IsZero()` check to BEFORE the `AddFinalizer` check |
| Object disappears before cleanup runs | Finalizer removed before cleanup completes (removed in wrong order) | Always run cleanup first; only call RemoveFinalizer after cleanup returns nil |
| Cleanup called N times and fails each time (external API down) | Cleanup function not idempotent; each retry fails with a different error | Treat "not found" as success in cleanup; add timeout context |

---

## Checkpoint

**1. What does the API server do when `kubectl delete website my-site` is called and the Website has a finalizer?**

The API server sets `.metadata.deletionTimestamp` to the current time and returns 200 OK to the client. The object is NOT deleted from etcd. The object continues to appear in `kubectl get websites`. The controller's Watch event fires with the updated object (DeletionTimestamp now non-zero). The controller's Reconcile function is responsible for running cleanup and removing the finalizer. Only after all finalizers are removed does the API server delete the object from etcd.

**2. Why must you check `DeletionTimestamp` BEFORE adding the finalizer?**

If you check deletion after the finalizer check, you might add a finalizer to an object that is already being deleted. This creates a situation where you've just added a finalizer to a terminating object — your cleanup will then run, but you've lengthened the deletion process and may confuse your own cleanup logic (which checks for things that may already be partially cleaned up).

**3. State the "remove finalizer last" rule and explain why violating it is irreversible.**

The rule: cleanup must fully succeed before you call `RemoveFinalizer`. If you remove the finalizer first, the object's finalizer list becomes empty, the API server deletes the object from etcd, and there is no longer any record of what needed to be cleaned up. You cannot re-add the finalizer to a deleted object. The external resource (DNS entry, cloud load balancer, etc.) is permanently leaked.

**4. How do you make a cleanup function idempotent? Give an example.**

Treat "already done" as success. For a Kubernetes resource deletion: check `apierrors.IsNotFound(err)` and return nil if the resource is gone — it was cleaned up on a previous attempt. For an external API call: treat the "entry not found" response from the external API as a success, not an error. The key: idempotency means "calling N times produces the same outcome as calling once."

**5. What is the namespace-stuck-Terminating failure mode? How do you diagnose it?**

A namespace stuck in Terminating has resources inside with finalizers whose controllers are either not running or repeatedly failing cleanup. Diagnose: `kubectl get namespace dojo-operators -o jsonpath='{.status.phase}'` returns Terminating. `kubectl get websites,pods,configmaps -n dojo-operators --show-finalizers` lists objects with pending finalizers. `kubectl describe website my-site -n dojo-operators` shows the Events from the cleanup attempts.

**6. What is the difference between background, foreground, and orphan cascading deletion?**

Background (default): parent object is immediately deleted from etcd; GC asynchronously deletes owned children. Foreground: a `foreground` finalizer is added to the parent; GC deletes children first, then removes the finalizer; parent disappears after all children are gone — deterministic ordering. Orphan: parent is deleted; children are left running with their ownerReference still present but no parent — you explicitly accept leaked resources. Use `--cascade=foreground` when you need to verify children are gone before the parent disappears.

➡ Next up: **Status, Conditions, and Observability** — the standard conditions pattern, observedGeneration, and controller metrics.
