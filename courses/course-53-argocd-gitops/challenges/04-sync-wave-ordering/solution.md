# Solution — Sync Wave Ordering

## Commands

```bash
# Job must run before all wave-0 resources
kubectl annotate job db-migrate -n dojo-wave \
  argocd.argoproj.io/sync-wave='-1'

# Deployment must run after wave-0 resources
kubectl annotate deployment app -n dojo-wave \
  argocd.argoproj.io/sync-wave='1'
```

## Verify Annotations

```bash
kubectl get job db-migrate -n dojo-wave \
  -o jsonpath='{.metadata.annotations.argocd\.argoproj\.io/sync-wave}'
# → -1

kubectl get deployment app -n dojo-wave \
  -o jsonpath='{.metadata.annotations.argocd\.argoproj\.io/sync-wave}'
# → 1
```

## How ArgoCD Processes Waves

When a sync operation runs:
1. ArgoCD groups all resources by wave number
2. Wave -1 resources are created/updated first; ArgoCD waits for all to be Healthy
3. For a Job, Healthy = `status.succeeded >= 1` (the Job's Pod must complete successfully)
4. Only when every wave -1 resource is Healthy does ArgoCD proceed to wave 0
5. Wave 0 resources (ConfigMap, Service) are applied; ArgoCD waits for Healthy
6. Finally wave 1 resources (Deployment) are applied

## The Job Health Check

ArgoCD's built-in health check for Jobs:
- `Healthy`: `status.succeeded` >= `spec.completions` (or >= 1 if completions unset)
- `Progressing`: Job is running but not yet succeeded
- `Degraded`: Job has `status.failed` > `spec.backoffLimit`

A Job that fails (backoff limit exceeded) causes the wave to fail. ArgoCD marks the entire sync as `Failed` rather than proceeding to the next wave. This is the safety mechanism — a failed migration prevents the app from starting against an inconsistent schema.

## Production Pattern: PreSync Hook Instead of Wave

For migrations that must run before ANY resource in wave 0, use a PreSync hook:
```yaml
metadata:
  annotations:
    argocd.argoproj.io/hook: PreSync
    argocd.argoproj.io/hook-delete-policy: BeforeHookCreation
```

The difference: `sync-wave: -1` runs the Job as a managed resource (stays in the cluster after completion). A PreSync hook runs the Job before the main sync begins and deletes it afterwards. Use PreSync hooks for database backups and pre-flight checks; use negative waves for migration Jobs you want to track in the resource tree.
