# Module 2 — ArgoCD Architecture

## Component Overview

ArgoCD consists of five independent processes. Understanding which process does what is essential for debugging performance problems and designing HA deployments.

```
┌────────────────────────────────────────────────────────┐
│                    ArgoCD Cluster                       │
│                                                         │
│  ┌──────────────┐    gRPC     ┌─────────────────────┐  │
│  │  API Server  │◄───────────►│  Application        │  │
│  │  (argocd-    │             │  Controller         │  │
│  │   server)    │             │  (argocd-           │  │
│  └──────┬───────┘             │   application-      │  │
│         │REST/gRPC            │   controller)       │  │
│  ┌──────▼───────┐    gRPC     └────────┬────────────┘  │
│  │  Repo Server │◄────────────────────►│               │
│  │  (argocd-    │                      │k8s API        │
│  │   repo-      │             ┌────────▼────────────┐  │
│  │   server)    │             │  Target Clusters    │  │
│  └──────────────┘             └─────────────────────┘  │
│         │                                               │
│  ┌──────▼───────┐  ┌──────────┐  ┌────────────────┐   │
│  │   Redis       │  │   Dex    │  │ Notifications  │   │
│  │  (cache)      │  │  (OIDC)  │  │   Controller   │   │
│  └──────────────┘  └──────────┘  └────────────────┘   │
└────────────────────────────────────────────────────────┘
```

## Application Controller

The core reconciliation engine. Runs as a StatefulSet (not Deployment) so each replica owns a stable ordinal — this is the basis of sharding.

**What it does:**
- Watches the ArgoCD API server for Application resources
- Calls the Repo Server to get rendered manifests for each Application
- Calls the target cluster's Kubernetes API to list live resources
- Computes the diff (three-way merge using the `last-applied-configuration` annotation)
- Writes sync status and health status back to the Application object
- Executes sync operations when triggered

**Reconciliation loop internals:**  
The controller maintains an in-memory work queue. Each Application is a queue item. When the queue item is processed:
1. The controller checks its local cache (backed by informers on the target cluster) for live resource state.
2. It calls the Repo Server's `GenerateManifests` RPC to get desired state.
3. It computes a resource tree diff.
4. If `selfHeal` is enabled and there's drift, it enqueues a sync operation immediately.

**StatefulSet sharding:** In a fleet of 500+ Applications, one Application Controller instance cannot keep up. ArgoCD supports `--sharding-algorithm` (round-robin or consistent-hash). With N replicas, Application Controller replica K processes all Applications where `hash(app.name) % N == K`. This scales both CPU (manifest comparison) and memory (informer caches for target clusters).

## Repo Server

The manifest rendering engine. Runs as a Deployment (stateless).

**What it does:**
- Clones/fetches Git repos (SSH keys, HTTPS tokens stored as K8s Secrets)
- Runs Helm template, kustomize build, or plain directory listing
- Caches rendered manifests in Redis (keyed by repo URL + revision SHA + app config hash)
- Serves rendered manifests to the Application Controller via gRPC

**Security boundary:** The Repo Server runs in a restricted Pod — no access to other cluster resources. It has filesystem access to cloned repos. The `--repo-server-strict-tls` flag forces mTLS between the API Server / Application Controller and the Repo Server.

**Plugin system:** ArgoCD Config Management Plugins (CMP) run as sidecar containers on the Repo Server Pod. This is how ArgoCD Vault Plugin (AVP) works — it's a CMP that post-processes manifests and injects secrets from Vault after rendering. CMPs run in the same security context restrictions as the Repo Server itself.

**Cache invalidation:** `argocd app get --refresh` calls the API Server, which signals the Repo Server to drop its Redis cache entry for that app and re-render. The Application Controller then picks up the new rendered output on its next reconcile cycle.

## API Server

The control plane gateway. Exposes a gRPC and a REST/HTTP gateway. The Web UI and `argocd` CLI both speak to the API Server.

**What it does:**
- Authentication (local accounts, SSO via Dex, JWT validation)
- Authorization (RBAC policy evaluation against `argocd-rbac-cm` ConfigMap)
- Serves the Web UI static assets
- Proxies Application sync/delete operations to the Application Controller
- Exposes Application and cluster events as a stream

**Scaling:** The API Server is stateless and can scale horizontally behind a LoadBalancer. Under high UI/API load, scale API Server replicas independently of the Application Controller.

## Redis

Shared cache between all ArgoCD components. Stores:
- Rendered manifest cache (Repo Server output)
- Cluster connection state
- Application refresh timestamps
- Lock state for sync operations (prevents concurrent syncs on the same Application)

Redis is a single point of failure in the default install. For HA, use `argocd-redis-ha` Helm chart or provision a managed Redis (Elasticache, Upstash) and point ArgoCD at it via the `--redis` flag.

## Dex

An OIDC identity provider bundled with ArgoCD. Dex federates external identity: GitHub OAuth, LDAP, SAML, any upstream OIDC provider. It issues JWT tokens that the ArgoCD API Server validates.

**How it fits in:** A user logs in → browser redirects to Dex → Dex redirects to GitHub/LDAP → GitHub authenticates → Dex issues a JWT → ArgoCD API Server receives the JWT and reads the `groups` claim → RBAC policy maps groups to ArgoCD roles.

**Dex is optional.** You can skip Dex and use ArgoCD local accounts or a direct OIDC connector (without the Dex intermediary). Module 6 covers this in depth.

## Reconciliation at Scale: What Actually Breaks

At 50 Applications, everything is fine. At 500:

| Bottleneck | Symptom | Fix |
|-----------|---------|-----|
| Repo Server manifest cache misses | High CPU on Repo Server, slow refresh | Increase Redis memory, tune `--repo-cache-expiration` |
| Application Controller single-threaded reconcile | Apps show stale sync status | Add Application Controller shards (StatefulSet replicas + sharding flag) |
| Redis connection exhaustion | "dial tcp ... connection refused" | Switch to Redis Sentinel / Cluster mode |
| Target cluster API rate limiting | "rate: limit reached" in Application Controller logs | Tune `--kubectl-parallelism-limit` per shard |
| Git remote rate limiting | "API rate limit exceeded" on GitHub | Use a Git mirror (Gitea) or GitLab in-cluster, or deploy ArgoCD with multiple SSH keys rotating per 5 min |

## HA Deployment Topology

```yaml
# Application Controller: N shards (StatefulSet replicas)
# Repo Server: 2+ replicas (stateless, behind ClusterIP)
# API Server: 2+ replicas (stateless, behind LoadBalancer)
# Redis: redis-ha (Sentinel with 3 nodes) or external managed Redis
```

The minimum viable HA config for a production fleet:
- 3 replicas of API Server (rolling update safe)
- 2 replicas of Repo Server
- 2 replicas of Application Controller with `ARGOCD_CONTROLLER_REPLICAS=2` and consistent-hash sharding
- Redis Sentinel (3 nodes)

## Informer Cache per Target Cluster

The Application Controller maintains a Kubernetes informer (a long-lived watch stream) to each target cluster. For N target clusters, the controller opens N informer connections. Memory footprint is roughly proportional to the number of resources managed per cluster.

This is why large multi-cluster ArgoCD installations use sharding: shard 0 owns clusters A-M, shard 1 owns clusters N-Z. Each shard only holds informers for its assigned clusters.

The informer reconnect logic uses exponential backoff. If a target cluster is unreachable for more than the `app-state-cache-expiration` window (default 1h), the Application shows as `Unknown` health.

## Reading ArgoCD Logs at a Glance

```bash
# Which apps are reconciling?
kubectl logs -n argocd deployment/argocd-application-controller \
  | grep "reconciling\|Reconciled"

# Repo server manifest render timing
kubectl logs -n argocd deployment/argocd-repo-server \
  | grep "Generating manifests\|generated manifest"

# API server auth issues
kubectl logs -n argocd deployment/argocd-server \
  | grep "Failed to\|unauthorized\|permission denied"
```

## Debugging ArgoCD Architecture

| Symptom | Likely cause | Fix |
|---------|-------------|-----|
| Application sync status is `Unknown` for hours | Target cluster unreachable; informer watch stream broken; `app-state-cache-expiration` window exceeded | Check `argocd cluster list` for the target cluster; look for connection errors in Application Controller logs |
| Repo Server returns stale manifests after a Helm chart update | Redis manifest cache not evicted; mutable tag (`HEAD`) cached at old SHA | Run `argocd app get --refresh <app>` to invalidate cache |
| Application Controller CPU constantly at 100% | Too many Applications for a single shard; reconcile burst on startup | Scale Application Controller StatefulSet replicas; set `ARGOCD_CONTROLLER_REPLICAS`; switch to `consistent-hash` sharding |
| `dial tcp ... connection refused` errors in Application Controller | Redis connection exhaustion; single Redis instance overloaded | Switch to Redis Sentinel mode or external managed Redis |
| API Server returns 503 under load | API Server overloaded; insufficient replicas behind LoadBalancer | Scale API Server Deployment horizontally (it is stateless) |
| "API rate limit exceeded" for GitHub | Too many Repo Server manifest requests against GitHub's API | Deploy an in-cluster Git mirror (Gitea) or use ArgoCD's repo caching more aggressively |
| New cluster adds 500+ Applications; old ones get stale | round-robin sharding created a hot shard | Migrate to `consistent-hash` sharding algorithm to distribute load evenly |

### Diagnose each

```bash
# Is the Application Controller keeping up with reconcile work?
kubectl logs -n argocd statefulset/argocd-application-controller \
  | grep -E "reconcile|error|slow" | tail -30

# Which shard owns a given Application?
kubectl get app <app-name> -n argocd \
  -o jsonpath='{.metadata.annotations.argocd\.argoproj\.io/controller-shard}'

# How deep is the reconcile work queue per shard?
kubectl port-forward -n argocd statefulset/argocd-application-controller 8082:8082 &
curl -s localhost:8082/metrics | grep argocd_app_reconcile

# What is the Repo Server spending time on?
kubectl logs -n argocd deployment/argocd-repo-server \
  | grep -E "Generating|generated|error" | tail -20
```

## Checkpoint

You're ready for the next module when you can, without looking anything up:

1. Name the five ArgoCD components and state which are StatefulSets, which are Deployments, and why.
2. Explain the sequence of steps the Application Controller takes to decide that an Application is `OutOfSync`.
3. Describe what the Repo Server caches, where it stores the cache, and what command invalidates it.
4. Explain why the Application Controller opens one informer connection per target cluster and what the memory implication is at 50 clusters.
5. Describe two config changes required to shard the Application Controller across three replicas, and explain why `consistent-hash` is preferred over `round-robin`.
6. Explain how a Config Management Plugin (CMP) is deployed and why it runs as a sidecar on the Repo Server rather than as a separate Deployment.
7. Explain the role of Redis in the ArgoCD architecture and describe what breaks if Redis becomes unavailable.
8. Given that the API Server is stateless but the Application Controller is not, explain the correct horizontal scaling strategy for each under high UI load.

➡ Next: Module 3 — App-of-Apps Pattern
