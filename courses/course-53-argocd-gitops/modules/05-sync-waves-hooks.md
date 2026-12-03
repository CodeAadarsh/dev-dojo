# Module 5 — Sync Waves & Hooks

## The Resource Ordering Problem

A typical application deployment has ordering constraints:
- CRDs must exist before CRs that use them
- A database migration Job must complete before the app Deployment starts
- A namespace must exist before resources are deployed into it
- A Secret (from External Secrets) must be populated before the Pod that mounts it starts

Kubernetes has no native ordering mechanism for `kubectl apply` of a manifest set. ArgoCD provides two mechanisms: **sync waves** (declarative ordering via annotations) and **sync hooks** (lifecycle-aware Jobs or workflows).

## Sync Waves

A wave is an integer assigned to a resource via annotation. ArgoCD syncs all resources of wave N before moving to wave N+1. Resources without a wave annotation are wave 0.

```yaml
apiVersion: batch/v1
kind: Job
metadata:
  name: db-migrate
  annotations:
    argocd.argoproj.io/sync-wave: "-1"   # run BEFORE wave 0
```

```yaml
apiVersion: apps/v1
kind: Deployment
metadata:
  name: app
  annotations:
    argocd.argoproj.io/sync-wave: "1"    # run AFTER wave 0
```

```yaml
apiVersion: v1
kind: ConfigMap
metadata:
  name: app-config
  # No annotation → wave 0 (default)
```

**Wave ordering:**
1. Wave -1: db-migrate Job (must complete before app starts)
2. Wave 0: ConfigMap, Services, Secrets (default; no annotation needed)
3. Wave 1: Deployment (depends on ConfigMap and db-migrate Job)
4. Wave 2: Ingress (depends on Service existence)

**Wave progression rule:** ArgoCD waits for all resources in wave N to become `Healthy` before syncing wave N+1 resources. For a Job, `Healthy` means `status.succeeded >= 1`. For a Deployment, `Healthy` means all replicas are ready.

**Negative waves** (wave -1, -2, etc.) run before the default wave 0. Use negative waves for:
- Database migrations
- Namespace creation
- CRD installation
- Configuring prerequisites

## Hook Types

Hooks are resources that run at specific points in the sync lifecycle, then are discarded. They are not managed as ongoing resources.

```yaml
metadata:
  annotations:
    argocd.argoproj.io/hook: PreSync      # or Sync, PostSync, SyncFail, Skip
    argocd.argoproj.io/hook-delete-policy: HookSucceeded  # delete after success
```

**Hook phases:**

| Hook | When it runs | Use case |
|------|-------------|----------|
| `PreSync` | Before any resources are synced | DB backup, pre-flight checks, draining traffic |
| `Sync` | During the main sync, alongside wave 0 resources | Custom deployment steps |
| `PostSync` | After all resources are Healthy | Smoke tests, cache warming, sending notifications |
| `SyncFail` | Only when the sync fails | Alerting, rollback triggers, cleanup |
| `Skip` | Never synced; ArgoCD ignores this resource | Used to disable a resource without removing it from Git |

Hooks are always Pods, Jobs, or Workflows (Argo Workflows if installed). ArgoCD watches the hook resource for completion.

## Hook Delete Policy

```yaml
argocd.argoproj.io/hook-delete-policy: HookSucceeded
```

| Policy | Behavior |
|--------|---------|
| `HookSucceeded` | Delete the hook resource after it succeeds |
| `HookFailed` | Delete the hook resource after it fails |
| `BeforeHookCreation` | Delete any previous hook resource before creating a new one (prevents accumulating failed Jobs) |

For recurring syncs, always use `BeforeHookCreation` on hooks that create Jobs — otherwise each sync attempt creates a new Job with a numeric suffix and old failed Jobs pile up.

```yaml
annotations:
  argocd.argoproj.io/hook: PreSync
  argocd.argoproj.io/hook-delete-policy: BeforeHookCreation
```

## Wave + Hook Interaction

Waves and hooks are orthogonal:
- A hook runs in its lifecycle phase regardless of wave
- A non-hook resource with a wave annotation runs in wave order within the main `Sync` phase
- You can combine them: a PreSync hook with wave -1 runs before other PreSync hooks with wave 0

**Ordering a database migration with a rollout gate:**

```yaml
# PreSync: Take a DB backup (runs before anything changes)
metadata:
  annotations:
    argocd.argoproj.io/hook: PreSync
    argocd.argoproj.io/hook-delete-policy: BeforeHookCreation
---
# Wave -1: Run DB migration (must complete before app Pods start)
metadata:
  annotations:
    argocd.argoproj.io/sync-wave: "-1"
---
# Wave 0: ConfigMap, Services (default)
---
# Wave 1: Deployment (starts after migration Job succeeds)
metadata:
  annotations:
    argocd.argoproj.io/sync-wave: "1"
---
# PostSync: Smoke test (runs after everything is Healthy)
metadata:
  annotations:
    argocd.argoproj.io/hook: PostSync
    argocd.argoproj.io/hook-delete-policy: HookSucceeded
```

## Sync Windows

Sync windows restrict when ArgoCD will perform automated syncs. Manual syncs can optionally be allowed or denied independently.

```yaml
apiVersion: argoproj.io/v1alpha1
kind: AppProject
metadata:
  name: production
spec:
  syncWindows:
    - kind: allow
      schedule: "0 9 * * 1-5"   # 09:00 Mon-Fri (UTC)
      duration: 8h
      applications:
        - '*'
      namespaces:
        - 'production-*'
      manualSync: true            # allow manual syncs inside the window
    - kind: deny
      schedule: "0 17 * * 5"    # 17:00 Friday
      duration: 60h              # block until 17:00 Sunday (weekend freeze)
      applications:
        - '*'
      manualSync: false          # deny even manual syncs during this window
```

**Evaluation order:** ArgoCD evaluates windows in order. If an `allow` window and a `deny` window both match, the `deny` window wins. If no window matches, the behavior depends on `defaultSyncWindow` (default: allow if no windows configured; block if at least one `allow` window exists).

**Check active windows:**
```bash
argocd proj windows list production
argocd app sync frontend --dry-run  # shows "sync window is blocking" error if blocked
```

## Resource Health Checks

ArgoCD has built-in health checks for standard Kubernetes resources. The check for each resource type produces one of: `Healthy`, `Progressing`, `Degraded`, `Suspended`, `Missing`, `Unknown`.

Built-in checks (selected):

| Resource | Healthy when |
|----------|-------------|
| Deployment | `availableReplicas == spec.replicas` |
| StatefulSet | All pods ready, current revision = update revision |
| DaemonSet | `numberReady == desiredNumberScheduled` |
| Job | `succeeded >= completions` |
| PVC | `phase == Bound` |
| Ingress | At least one `loadBalancer.ingress` entry |

For CRDs, ArgoCD has no built-in check → defaults to `Healthy` (which is misleading). Module 8 covers writing custom Lua health checks for CRDs.

## Blocking on Hooks in Practice

A common mistake: using a PostSync smoke test that always fails (a flaky test), which blocks the sync from completing. ArgoCD considers the sync still `Running` until all PostSync hooks complete. If a PostSync hook fails, the sync phase transitions to `Failed`.

Mitigation:
- Keep PostSync hooks idempotent and fast
- Use `SyncFail` hooks for cleanup when PostSync hooks fail
- Set a `activeDeadlineSeconds` on Job hooks to prevent indefinite blocking

```yaml
spec:
  template:
    spec:
      activeDeadlineSeconds: 120   # fail the hook after 2 minutes
      restartPolicy: Never
```

## Debugging Sync Order Issues

```bash
# See the full resource tree with wave numbers
argocd app get myapp --show-operation

# Check hook status
argocd app resources myapp | grep hook

# Force a sync with debug output
argocd app sync myapp --debug

# See why a resource is considered OutOfSync
argocd app diff myapp --hard-refresh
```

If a wave-ordered resource is stuck in `Progressing`, the next wave never starts. Use:
```bash
kubectl describe <resource> -n <namespace>
kubectl get events -n <namespace> --sort-by='.lastTimestamp'
```
to find why the resource is not reaching `Healthy`.

## Checkpoint

You're ready for the next module when you can, without looking anything up:

1. Explain the resource ordering problem that sync waves solve and name three concrete ordering constraints in a real application deployment.
2. Describe what wave -1 means and walk through the order in which ArgoCD processes waves -1, 0, and 2 during a sync.
3. Explain what a PreSync hook is and how it differs from a wave -5 annotation on a Job.
4. Describe the four sync hook types (PreSync, Sync, PostSync, SyncFail) and give a concrete use case for each.
5. Explain what `hook.deletePolicy: HookSucceeded` does and why leaving hook resources on-cluster is a problem for large fleets.
6. Describe what happens in the next sync cycle if a PreSync hook Job exits with code 1.
7. Explain how to set a timeout on a sync hook and what ArgoCD does when the timeout is reached.
8. Given a Deployment stuck `Progressing` in wave 1, explain why wave 2 never starts and how you would diagnose the root cause.

➡ Next: Module 6 — RBAC & Multitenancy
