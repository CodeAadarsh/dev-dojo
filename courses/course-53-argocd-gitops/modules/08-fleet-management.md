# Module 8 — Fleet Management at Scale

## What "Scale" Means for ArgoCD

A single ArgoCD instance managing 10 clusters and 100 Applications operates comfortably on default settings. At 50+ clusters and 1000+ Applications, you hit real limits:

| Scale inflection point | What breaks |
|----------------------|------------|
| ~100 Applications | Application Controller CPU spikes on reconcile burst |
| ~20 clusters | Repo Server memory grows with per-cluster manifest caches |
| ~500 Applications | Redis memory exhaustion if manifest caches aren't bounded |
| ~50 clusters with large manifests | Application Controller informer goroutine count triggers K8s apiserver limits |

This module covers the operational patterns that keep ArgoCD functioning at fleet scale.

## Application Controller Sharding

The Application Controller is the bottleneck. It owns:
- One goroutine per managed cluster (the informer watch stream)
- A reconciliation goroutine per Application

Sharding splits the Application set across multiple Application Controller replicas. Each shard independently reconciles its subset.

**Enable sharding:**
```bash
# Scale the StatefulSet to N shards
kubectl scale statefulset argocd-application-controller -n argocd --replicas=3

# Set the env var so each shard knows the total (injected via Downward API in production)
# argocd-application-controller StatefulSet env:
- name: ARGOCD_CONTROLLER_REPLICAS
  value: "3"
```

**Sharding algorithms:**
- `round-robin` (default): Application N goes to shard `N % total_shards`. Simple but can create hot shards if Applications are added in bursts.
- `consistent-hash` (v2.8+): Uses a consistent hash ring. Adding/removing shards redistributes fewer Applications. Preferred for dynamic scaling.

```yaml
# argocd-cmd-params-cm ConfigMap
data:
  controller.sharding.algorithm: consistent-hash
```

**Monitoring shards:** Each Application Controller shard exposes Prometheus metrics at `:8082/metrics`. The key metric: `argocd_app_reconcile_duration_seconds` — if p99 latency exceeds 30s, add shards.

## Cluster Registration at Scale

ArgoCD stores cluster credentials as Kubernetes Secrets in the `argocd` namespace. At 100+ clusters:

**Labeling strategy:** Every cluster Secret should have labels for all dimensions you'll use in ApplicationSet generators:
```bash
argocd cluster add prod-eu-west-1 \
  --label env=production \
  --label region=eu-west-1 \
  --label cloud=aws \
  --label tier=1
```

**Cluster health monitoring:** ArgoCD tracks cluster connectivity. Use:
```bash
argocd cluster list        # shows connection status
kubectl get secret -n argocd -l argocd.argoproj.io/secret-type=cluster \
  -o jsonpath='{range .items[*]}{.metadata.name}{"\t"}{.metadata.labels}{"\n"}{end}'
```

**Orphaned cluster entries:** When a cluster is decommissioned, its ArgoCD entry must be removed explicitly:
```bash
argocd cluster rm prod-eu-west-1
```
ArgoCD continues trying to connect to removed clusters until the Secret is deleted, burning reconcile capacity.

## ApplicationSet Templating for 100+ Clusters

The matrix generator with the cluster + git directory generators is the fleet standard pattern:

```yaml
generators:
  - matrix:
      generators:
        - clusters:
            selector:
              matchLabels:
                env: production
        - git:
            repoURL: https://github.com/myorg/platform-apps.git
            revision: HEAD
            directories:
              - path: 'apps/*'
  template:
    metadata:
      name: '{{name}}-{{path.basename}}'
    spec:
      destination:
        server: '{{server}}'
        namespace: '{{path.basename}}'
      source:
        repoURL: https://github.com/myorg/platform-apps.git
        targetRevision: HEAD
        path: '{{path}}'
        helm:
          parameters:
            - name: cluster.name
              value: '{{name}}'
            - name: cluster.env
              value: '{{metadata.labels.env}}'
            - name: cluster.region
              value: '{{metadata.labels.region}}'
```

**Per-cluster overrides without modifying the ApplicationSet:** Use values files per cluster:
```
apps/frontend/
  Chart.yaml
  values.yaml                    ← base values
  values-prod-eu-west-1.yaml     ← cluster override (committed by cluster owner)
  values-prod-us-east-1.yaml
```

In the ApplicationSet template:
```yaml
helm:
  valueFiles:
    - values.yaml
    - 'values-{{name}}.yaml'   # ArgoCD ignores this if the file doesn't exist (optional)
```

## Health Checks at Scale

ArgoCD's health check pipeline runs for every resource on every reconcile. At 50 clusters × 1000 resources = 50,000 health evaluations per refresh cycle. Performance matters.

**Built-in health checks** run as compiled Go code — fast. **Custom Lua health checks** (for CRDs) run via the GopherLua interpreter on each reconcile cycle. Keep Lua scripts simple; avoid heavy loops.

**Health aggregation:** Application health is the worst health of any resource in the Application. One `Degraded` resource makes the entire Application `Degraded`. This is intentional but can be noisy during rolling updates (Pods temporarily in `Progressing`).

**Ignore differences for auto-scaling:** If an HPA manages `spec.replicas`, ArgoCD will constantly show the Deployment as OutOfSync (HPA changes replicas; Git has a fixed value). Fix:
```yaml
spec:
  ignoreDifferences:
    - group: apps
      kind: Deployment
      jsonPointers:
        - /spec/replicas       # ignore replica count diffs
```

## Notifications

ArgoCD Notifications Controller watches Application events and sends messages to configured services (Slack, PagerDuty, Datadog, webhooks, email).

**Core concepts:**
- **Triggers:** conditions that fire (e.g., `on-sync-failed`, `on-health-degraded`, `on-deployed`)
- **Templates:** message format (Markdown, JSON, etc.)
- **Subscriptions:** which Applications should trigger which notifications (via annotations or global defaults)

**Configmap-based configuration:**
```yaml
apiVersion: v1
kind: ConfigMap
metadata:
  name: argocd-notifications-cm
  namespace: argocd
data:
  # Service (where to send)
  service.slack: |
    token: $slack-token
    username: ArgoCD

  # Template (what to send)
  template.app-sync-failed: |
    message: |
      Application {{.app.metadata.name}} failed to sync.
      Revision: {{.app.status.operationState.syncResult.revision}}
      Error: {{.app.status.operationState.message}}

  # Trigger (when to send)
  trigger.on-sync-failed: |
    - when: app.status.operationState.phase in ['Error', 'Failed']
      oncePer: app.status.operationState.syncResult.revision
      send: [app-sync-failed]
```

**Subscribe an Application:**
```yaml
metadata:
  annotations:
    notifications.argoproj.io/subscribe.on-sync-failed.slack: "platform-alerts"
```

**Global subscriptions** (notify for ALL Applications without per-Application annotations):
```yaml
# argocd-notifications-cm
data:
  subscriptions: |
    - recipients:
        - slack:platform-alerts
      triggers:
        - on-health-degraded
        - on-sync-failed
```

## Cluster Lifecycle Management

**Cluster onboarding automation:**
```bash
# 1. Register cluster (triggered by cluster provisioning pipeline)
argocd cluster add new-cluster-context \
  --name new-cluster \
  --label env=production \
  --label region=us-west-2

# 2. Apply bootstrap Application (via ArgoCD API or kubectl)
# ApplicationSet with cluster generator picks up the new cluster automatically
# No manual Application creation needed
```

**Cluster decommissioning:**
```bash
# 1. Remove from ArgoCD (stops reconciling, leaves workloads in place)
argocd cluster rm old-cluster

# 2. Remove cluster label to stop ApplicationSet from regenerating it
# 3. The generated Applications disappear from ArgoCD on the next ApplicationSet reconcile
```

## GitOps Repository Structure for Fleets

```
fleet-gitops/
├── clusters/
│   ├── _cluster-template/        ← base values/overlays all clusters inherit
│   ├── prod-eu-west-1/
│   │   ├── cluster.yaml          ← cluster metadata (name, region, tier)
│   │   └── overrides/            ← per-cluster Helm value overrides
│   └── prod-us-east-1/
├── platform/                     ← platform-level apps (all clusters)
│   ├── cert-manager/
│   ├── external-secrets/
│   └── monitoring/
├── apps/                         ← tenant workloads
│   ├── team-alpha/
│   └── team-beta/
└── applicationsets/              ← ApplicationSet manifests
    ├── platform-apps.yaml        ← deploys platform/ to all clusters
    └── tenant-apps.yaml          ← deploys apps/ per-team per-cluster
```

This layout makes the ApplicationSet generators straightforward (glob `clusters/*` for cluster list, glob `platform/*` for app list) and keeps team ownership clear (each team owns their `apps/team-name/` directory).

## Key Metrics to Instrument

| Metric | Why |
|--------|-----|
| `argocd_app_reconcile_duration_seconds` p99 | Detect Application Controller overload |
| `argocd_cluster_api_resource_objects` | Track cluster resource count growth |
| `argocd_app_info{sync_status="OutOfSync"}` | Fleet drift rate |
| `argocd_repo_pending_requests_total` | Repo Server queue depth |
| Redis `used_memory` | Cache capacity planning |
| `argocd_notifications_deliveries_total` | Alert delivery reliability |

Alert when: `app_reconcile_duration` p99 > 60s (overloaded), `OutOfSync` count > 5% of fleet (systematic drift), Redis `used_memory` > 80% of `maxmemory` (eviction risk).

## Debugging Fleet Management

| Symptom | Likely cause | Fix |
|---------|-------------|-----|
| Application Controller p99 reconcile latency > 60s | Too few Application Controller shards for the fleet size; reconcile work queue is backed up | Add shards to the Application Controller StatefulSet; check `argocd_app_reconcile_duration_seconds` metric |
| Applications show `Unknown` health across an entire cluster | The Application Controller lost its informer watch to that cluster (network partition, API server restarted) | Check cluster connectivity with `argocd cluster list`; look for reconnect attempts in controller logs |
| Redis `used_memory` hits `maxmemory`; Applications show stale state | Manifest cache not expiring; too many unique manifests cached | Tune `--repo-cache-expiration`; increase Redis `maxmemory`; switch to Redis Cluster mode |
| A decommissioned cluster keeps causing controller log errors | Old cluster Secret still exists in the `argocd` namespace | Run `argocd cluster rm <cluster-name>` to remove the stale entry |
| Notifications are not delivered for some Applications | Notification subscription annotation is missing; global subscription not configured | Check the Application annotation `notifications.argoproj.io/subscribe.*`; check `argocd-notifications-cm` for global subscriptions |
| ApplicationSet doesn't generate Applications for a new cluster | New cluster Secret is missing the labels the cluster generator selects on | Label the cluster Secret: `argocd cluster add ... --label env=production` |
| HPA causes constant `OutOfSync` for a Deployment | `spec.replicas` is managed by HPA but fixed in Git | Add `ignoreDifferences` for `/spec/replicas` on the Deployment |

### Diagnose each

```bash
# Check reconcile latency across all shards
kubectl port-forward -n argocd statefulset/argocd-application-controller 8082:8082 &
curl -s localhost:8082/metrics \
  | grep 'argocd_app_reconcile_duration_seconds_bucket' | grep 'le="30"'

# Which Applications are OutOfSync across the fleet?
kubectl get app -n argocd \
  -o custom-columns='NAME:.metadata.name,CLUSTER:.spec.destination.server,SYNC:.status.sync.status' \
  | grep OutOfSync

# Check cluster connectivity health
argocd cluster list --output table

# Check notification delivery failures
kubectl logs -n argocd deployment/argocd-notifications-controller \
  | grep -E "failed|error|Error" | tail -20
```

## Checkpoint

You're ready for the next module when you can, without looking anything up:

1. Explain at what Application count a single Application Controller shard starts to degrade and what the first observable symptom is.
2. Describe the two available sharding algorithms and explain why `consistent-hash` is preferred when shards are added dynamically.
3. Explain what an orphaned cluster entry is, what damage it causes, and the exact command to remove it.
4. Write the ApplicationSet template fields needed to pass the cluster name, region, and environment as Helm parameters to each generated Application.
5. Explain what `ignoreDifferences` with a `jsonPointers` entry does and give the exact YAML needed to suppress HPA replica drift.
6. Describe the three concepts in ArgoCD Notifications (triggers, templates, subscriptions) and explain how a global subscription works.
7. Name five Prometheus metrics you would alert on to detect a deteriorating fleet and state the threshold for each.
8. Walk through the full cluster onboarding automation: from `argocd cluster add` to the new cluster having its platform applications deployed.
9. Explain the GitOps repository structure for a 100-cluster fleet and justify why `applicationsets/` is a separate top-level directory.

➡ Next: Challenge 01 — App Out of Sync
