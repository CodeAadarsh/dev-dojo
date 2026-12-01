# App Out of Sync

An ops engineer ran `kubectl scale deployment guestbook-ui --replicas=3` directly against production to handle a traffic spike during an incident. The incident is resolved but nobody reverted the change. Git says the guestbook should have 1 replica; the cluster has 3. ArgoCD has detected the drift and shows the Application as `OutOfSync`.

This is the most common day-two GitOps failure mode: manual cluster intervention that leaves the cluster state diverged from the Git source of truth. Left uncorrected, it erodes trust in GitOps — "is the cluster running what Git says, or not?"

## Context

ArgoCD's reconciliation loop noticed the replica count changed and updated `Application.status.sync.status` from `Synced` to `OutOfSync`. It did NOT auto-correct it because `syncPolicy.automated` is not configured on this Application. Auto-correction requires a deliberate opt-in (`selfHeal: true`).

Your task: bring the Application back to `Synced+Healthy` without enabling auto-sync (this is a one-time correction, not a permanent policy change).

`setup.sh` will:
1. Install ArgoCD v2.11.0 in the `dojo-argocd` namespace
2. Create a `guestbook` Application pointing to `argoproj/argocd-example-apps/guestbook`
3. Trigger an initial sync to establish the baseline
4. Inject drift by patching `guestbook-ui` to 3 replicas

## Mission

Restore the `guestbook` Application to `Synced` + `Healthy` with the correct replica count (1) from Git.

| Check | Expected |
|-------|---------|
| `Application.status.sync.status` | `Synced` |
| `Application.status.health.status` | `Healthy` |
| `guestbook-ui` Deployment `spec.replicas` | `1` |

## Inspect the Drift

```bash
# See the drift summary
kubectl get app guestbook -n dojo-argocd \
  -o jsonpath='{.status.sync.status}{"\n"}'

# See which resource is out of sync
kubectl get app guestbook -n dojo-argocd \
  -o jsonpath='{range .status.resources[*]}{.kind}{"\t"}{.name}{"\t"}{.syncPhase}{"\t"}{.status}{"\n"}{end}'

# See the exact diff
kubectl get app guestbook -n dojo-argocd \
  -o jsonpath='{.status.sync.comparedTo}'
```

## Trigger a Sync

**Option A — via kubectl (no argocd CLI needed):**
```bash
kubectl patch app guestbook -n dojo-argocd --type merge \
  -p '{"operation":{"initiatedBy":{"username":"admin"},"sync":{"revision":"HEAD","prune":false}}}'
```

**Option B — via argocd CLI:**
```bash
# Port-forward the API server first
kubectl port-forward svc/argocd-server -n dojo-argocd 8080:443 &
# Get admin password
PASS=$(kubectl get secret argocd-initial-admin-secret -n dojo-argocd \
  -o jsonpath='{.data.password}' | base64 -d)
argocd login localhost:8080 --username admin --password "$PASS" --insecure
argocd app sync guestbook -n dojo-argocd
```

## Wait for Completion

```bash
# Poll until Synced
until [ "$(kubectl get app guestbook -n dojo-argocd -o jsonpath='{.status.sync.status}')" = "Synced" ]; do
  echo "Waiting..."
  sleep 3
done
echo "Synced."
```

## Verify

```bash
bash courses/course-53-argocd-gitops/challenges/01-app-out-of-sync/verify.sh
```
