# ArgoCD Notifications

The on-call team gets paged at 2am because an ArgoCD Application has been failing to sync for 4 hours. Nobody noticed because there were no alerts configured. The sync failure was introduced by a bad Helm values commit that got merged without review.

ArgoCD Notifications is the event-driven alerting system for ArgoCD Applications. It watches Application status changes and sends messages to configured services (Slack, PagerDuty, webhooks, email, etc.) when defined conditions are met.

This challenge: wire up sync failure alerting so the platform team never again discovers a broken deployment hours after the fact.

## Context

`setup.sh` has:
1. Installed ArgoCD (including the Notifications controller) in `dojo-argocd`
2. Deployed a fake webhook receiver (`webhook-echo`) in `dojo-argocd` — acts as a Slack-compatible endpoint
3. Created an empty `argocd-notifications-cm` ConfigMap

## Mission

Edit `argocd-notifications-cm` to add:

1. **Service** — where to send notifications (the fake webhook receiver)
2. **Template** — what message to send on sync failure
3. **Trigger** — when to send it (when sync phase is Error or Failed)

## Required ConfigMap Structure

```yaml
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
          {"text": "Application {{.app.metadata.name}} failed to sync. Phase: {{.app.status.operationState.phase}}"}

  trigger.on-sync-failed: |
    - when: app.status.operationState.phase in ['Error', 'Failed']
      oncePer: app.status.operationState.syncResult.revision
      send: [app-sync-failed]
```

## Apply the ConfigMap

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
          {"text": "Application {{.app.metadata.name}} sync failed"}
  trigger.on-sync-failed: |
    - when: app.status.operationState.phase in ['Error', 'Failed']
      send: [app-sync-failed]
EOF
```

## Understanding the Trigger Expression

The `when` field is a [expr-lang](https://github.com/antonmedv/expr) expression evaluated against the Application object. Available fields:

- `app.status.operationState.phase` — `Running`, `Succeeded`, `Failed`, `Error`
- `app.status.health.status` — `Healthy`, `Progressing`, `Degraded`, etc.
- `app.status.sync.status` — `Synced`, `OutOfSync`, `Unknown`
- `app.metadata.name` — Application name
- `app.metadata.labels` — Application labels

## Subscribe Applications to Triggers

By default, triggers fire for all Applications. To subscribe specific Applications:
```bash
kubectl annotate app guestbook -n dojo-argocd \
  notifications.argoproj.io/subscribe.on-sync-failed.fake-slack='platform-alerts'
```

## Check Notifications Controller Logs

```bash
kubectl logs -n dojo-argocd deployment/argocd-notifications-controller | tail -20
```

## Verify

```bash
bash courses/course-53-argocd-gitops/challenges/06-argocd-notifications/verify.sh
```
