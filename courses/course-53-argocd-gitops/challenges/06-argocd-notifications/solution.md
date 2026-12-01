# Solution — ArgoCD Notifications

## Full ConfigMap

```bash
kubectl apply -n dojo-argocd -f - <<'EOF'
apiVersion: v1
kind: ConfigMap
metadata:
  name: argocd-notifications-cm
  namespace: dojo-argocd
data:
  service.webhook.fake-slack: |
    url: http://webhook-echo.dojo-argocd.svc.cluster.local/webhook
    headers:
      - name: Content-Type
        value: application/json

  template.app-sync-failed: |
    webhook:
      fake-slack:
        method: POST
        body: |
          {
            "text": "Application *{{.app.metadata.name}}* sync FAILED",
            "phase": "{{.app.status.operationState.phase}}",
            "revision": "{{.app.status.operationState.syncResult.revision}}"
          }

  trigger.on-sync-failed: |
    - when: app.status.operationState.phase in ['Error', 'Failed']
      oncePer: app.status.operationState.syncResult.revision
      send: [app-sync-failed]
EOF
```

## Testing a Notification

To confirm the webhook fires, trigger a sync failure (use a fake revision):
```bash
# Create a deliberately broken Application
kubectl apply -n dojo-argocd -f - <<EOF
apiVersion: argoproj.io/v1alpha1
kind: Application
metadata:
  name: will-fail
  namespace: dojo-argocd
  annotations:
    notifications.argoproj.io/subscribe.on-sync-failed.fake-slack: "alerts"
spec:
  project: default
  source:
    repoURL: https://github.com/argoproj/argocd-example-apps.git
    targetRevision: nonexistent-branch-dojo-test
    path: guestbook
  destination:
    server: https://kubernetes.default.svc
    namespace: dojo-wave
EOF

# Trigger sync (will fail — branch does not exist)
kubectl patch app will-fail -n dojo-argocd --type merge \
  -p '{"operation":{"initiatedBy":{"username":"dojo"},"sync":{"revision":"HEAD"}}}'

# Check webhook-echo received the notification
kubectl logs -n dojo-argocd deployment/webhook-echo | tail -20

# Cleanup
kubectl delete app will-fail -n dojo-argocd
```

## `oncePer` Deduplication

The `oncePer: app.status.operationState.syncResult.revision` clause means: only fire this trigger once per commit SHA. Even if the sync fails and is retried 5 times on the same revision, only one notification is sent. Remove `oncePer` if you want an alert on every failed attempt.

## Production: Real Slack Integration

```yaml
data:
  service.slack: |
    token: $slack-token          # references key in argocd-notifications-secret
    username: ArgoCD
    icon: https://argocd.example.com/favicon.ico

  template.app-sync-failed: |
    message: |
      Application *{{.app.metadata.name}}* sync failed.
      Revision: {{.app.status.operationState.syncResult.revision}}
      Error: {{.app.status.operationState.message}}

  trigger.on-sync-failed: |
    - when: app.status.operationState.phase in ['Error', 'Failed']
      oncePer: app.status.operationState.syncResult.revision
      send: [app-sync-failed]
```

The `$slack-token` reference reads from a Secret named `argocd-notifications-secret` with key `slack-token`. Never put the actual token in the ConfigMap.
