# First Reconciler

The Website CRD is live in the cluster. Forty-seven Website objects exist in production. Zero backing Deployments. The on-call engineer filed the ticket an hour ago: *"Website operator deployed, CRD applied, objects created, nothing happens. Controller is running (no errors in logs). Deployments never appear. Blocks Platform v2 launch."*

The root cause: the reconciler stub returns `nil` immediately without doing anything. The CRD schema is correct. The controller is running. But the `Reconcile()` function has no implementation. The Website objects pile up with no effect.

## Context

`setup.sh` creates a Go module in `~/.kube-dojo-work/course-50/02-first-reconciler/` with:
- `website_types.go` — the Website type (do not modify)
- `reconciler.go` — stub `WebsiteReconciler` with empty `Reconcile()` and `panic("implement me")` helpers
- `reconciler_test.go` — a visible smoke test

No kind cluster required. The verify harness uses `controller-runtime/pkg/client/fake`.

## Mission

Implement these functions in `reconciler.go`:

### `Reconcile(ctx, req)`
Fetch the Website. If not found (deleted before reconcile runs), return nil. Otherwise, call `reconcileDeployment()` and `reconcileService()`.

### `reconcileDeployment(ctx, website)`
Ensure a Deployment named `website.Name` exists in `website.Namespace` with:
- `spec.replicas == website.Spec.Replicas`
- container name `"web"`, image `"nginx:1.27-alpine"`
- pod selector and template labels `{"app": website.Name}`
- **owner reference** via `controllerutil.SetControllerReference(website, deploy, r.Scheme)`

### `reconcileService(ctx, website)`
Ensure a ClusterIP Service named `website.Name` exists in `website.Namespace` with:
- selector `{"app": website.Name}`
- port 80, protocol TCP
- **owner reference** via `controllerutil.SetControllerReference(website, svc, r.Scheme)`

Use `controllerutil.CreateOrUpdate` for both — it handles create + update atomically.

## Verify Checks

`verify.sh` ships a hidden test file and runs `go test ./...`. All of the following must pass:

| Check | Expected |
|-------|----------|
| Website with replicas=3 → Deployment with 3 replicas | Deployment.spec.replicas == 3 |
| Website → Service with port 80 | Service.spec.ports[0].port == 80 |
| Deployment has ownerReference pointing to Website | ownerReferences[0].name == website.Name |
| Second identical Reconcile call succeeds (idempotency) | No error on second call |
| Change replicas=5 → reconcile again → Deployment updated | Deployment.spec.replicas == 5 |

## Why Owner References Matter

Without `SetControllerReference`, the Deployment is orphaned. When the Website is deleted, the Deployment continues to run. Over time, your cluster fills with zombie Deployments from long-deleted Websites. After 6 months on a busy platform, this was responsible for 40% of a team's compute bill — orphaned Deployments from websites decommissioned months ago.

With `SetControllerReference`, the Deployment has an `ownerReference` with `controller: true`. When the Website is deleted, the garbage collector finds all Deployments with that ownerReference and cascades the deletion automatically — no finalizer needed for in-cluster child resources.

Additionally: the `Owns(&appsv1.Deployment{})` call in `SetupWithManager` relies on this ownerReference. When someone manually deletes the Deployment, the watch detects the change, looks up the ownerReference, and enqueues the parent Website for reconcile. The reconciler then recreates the Deployment. Without the owner reference, manual deletions are never self-healed.

## Prerequisites

```bash
cd ~/.kube-dojo-work/course-50/02-first-reconciler
go mod tidy   # downloads controller-runtime, k8s.io/api, k8s.io/apimachinery (internet required once)
go test ./... # run the visible smoke test (expect failure until implemented)
```

## Verify

```bash
bash courses/course-50-k8s-operators/challenges/02-first-reconciler/verify.sh
```
