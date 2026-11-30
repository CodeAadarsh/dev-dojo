# Sync Wave Ordering

A platform team deployed a new microservice to production via ArgoCD. The deployment includes:
1. A `db-migrate` Job that applies database schema migrations
2. The `app` Deployment that runs the application

ArgoCD synced all resources simultaneously. The `app` Pods started before `db-migrate` completed. The app tried to query the new schema before it existed and crashed. The deployment had to be rolled back.

The fix is not application-level retry logic — it's correct ArgoCD sync wave annotations that enforce the ordering contract: **migration Job must succeed before the app Deployment starts**.

## Context

`setup.sh` created these resources in the `dojo-wave` namespace **without** sync-wave annotations:

| Resource | Kind | Current Wave | Should Be |
|---------|------|-------------|-----------|
| `app-config` | ConfigMap | 0 (default) | 0 (correct — no change needed) |
| `app-svc` | Service | 0 (default) | 0 (correct — no change needed) |
| `db-migrate` | Job | 0 (default) | **-1** (must run BEFORE wave 0) |
| `app` | Deployment | 0 (default) | **1** (must run AFTER wave 0) |

## Mission

Add `argocd.argoproj.io/sync-wave` annotations to enforce the ordering:

| Resource | Required Wave |
|---------|--------------|
| `db-migrate` Job | negative integer (e.g., `-1`) |
| `app` Deployment | positive integer (e.g., `1`) |

ConfigMap and Service should stay at wave 0 (no annotation needed).

## The Annotation

```
argocd.argoproj.io/sync-wave: "<integer>"
```

ArgoCD waits for all resources in wave N to become `Healthy` before moving to wave N+1. For a Job, `Healthy` means `status.succeeded >= 1`. For a Deployment, `Healthy` means all replicas are ready.

## Commands

```bash
# Add sync-wave annotation to the Job (run BEFORE wave 0)
kubectl annotate job db-migrate -n dojo-wave \
  argocd.argoproj.io/sync-wave='-1'

# Add sync-wave annotation to the Deployment (run AFTER wave 0)
kubectl annotate deployment app -n dojo-wave \
  argocd.argoproj.io/sync-wave='1'

# Verify annotations were applied
kubectl get job db-migrate -n dojo-wave \
  -o jsonpath='{.metadata.annotations.argocd\.argoproj\.io/sync-wave}'

kubectl get deployment app -n dojo-wave \
  -o jsonpath='{.metadata.annotations.argocd\.argoproj\.io/sync-wave}'
```

## Why Wave -1 for the Migration Job?

Negative waves run before wave 0. The sequence is:
```
Wave -1: db-migrate Job          ← runs first, waits for Job completion
Wave  0: app-config ConfigMap    ← then all wave-0 resources
          app-svc Service
Wave  1: app Deployment          ← only starts after wave 0 is Healthy
```

Using wave `0` for the Job would not give ordering guarantees — ArgoCD syncs all wave-0 resources simultaneously. The Job must be in a lower wave number than the resources that depend on it.

## Verify

```bash
bash courses/course-53-argocd-gitops/challenges/04-sync-wave-ordering/verify.sh
```
