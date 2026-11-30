# Solution — App Out of Sync

## Root Cause

`setup.sh` patched `guestbook-ui` Deployment `spec.replicas` from `1` to `3` directly on the cluster. Git defines `replicas: 1`. ArgoCD's three-way diff detected the discrepancy and set `Application.status.sync.status = OutOfSync`.

## Fix

Trigger a sync operation on the Application. ArgoCD will re-apply the manifests from Git, restoring `spec.replicas: 1`.

```bash
kubectl patch app guestbook -n dojo-argocd --type merge \
  -p '{"operation":{"initiatedBy":{"username":"admin"},"sync":{"revision":"HEAD","prune":false}}}'
```

Wait for completion:
```bash
until [ "$(kubectl get app guestbook -n dojo-argocd -o jsonpath='{.status.operationState.phase}')" = "Succeeded" ]; do
  sleep 3
done
echo "Sync complete"
```

Verify:
```bash
kubectl get app guestbook -n dojo-argocd \
  -o jsonpath='{.status.sync.status}{" "}{.status.health.status}{"\n"}'
# Expected: Synced Healthy
```

## Why This Works

ArgoCD's sync operation applies the rendered manifests from Git to the cluster using server-side apply. It includes a three-way merge that:
1. Computes what Git says (`desired`)
2. Reads the last-applied-configuration annotation (`base`)  
3. Reads the live cluster state (`live`)
4. Applies the diff of `desired` vs. `base+live`, keeping fields added by controllers but reverting fields that diverge from `desired`

For `spec.replicas`, the value is owned by the ArgoCD Application (not an HPA), so the sync sets it back to 1.

## Prevention

To prevent this drift from going unnoticed, enable self-heal:
```yaml
syncPolicy:
  automated:
    prune: false
    selfHeal: true    # automatically syncs when cluster drifts from Git
```

With `selfHeal: true`, ArgoCD would have corrected the replica count within 3 minutes of the drift being detected, without human intervention.
