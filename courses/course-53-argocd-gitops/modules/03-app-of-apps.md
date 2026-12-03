# Module 3 — App-of-Apps Pattern

## The Bootstrap Problem

ArgoCD manages Applications. But who creates the Applications? If you manage Application manifests in Git but apply them manually with `kubectl apply -f`, you've broken the GitOps loop for your ArgoCD config itself.

The App-of-Apps pattern solves this: a single root Application (applied once manually, or via a Helm chart bootstrap) manages a Git directory of child Application manifests. When you add a new Application YAML to that directory, ArgoCD detects it, creates the Application object, and that Application then manages its own target workload.

## Root Application Anatomy

```yaml
apiVersion: argoproj.io/v1alpha1
kind: Application
metadata:
  name: root
  namespace: argocd
  finalizers:
    - resources-finalizer.argocd.argoproj.io  # cascading delete
spec:
  project: default
  source:
    repoURL: https://github.com/myorg/gitops-repo.git
    targetRevision: HEAD
    path: clusters/production/apps  # directory of Application YAMLs
  destination:
    server: https://kubernetes.default.svc  # in-cluster
    namespace: argocd
  syncPolicy:
    automated:
      prune: true       # delete Applications removed from Git
      selfHeal: true    # re-create Applications manually deleted
    syncOptions:
      - CreateNamespace=true
```

The root Application's `destination.namespace` is `argocd` because it creates Application objects (which live in the ArgoCD namespace), not workload resources.

## Directory Layout

```
gitops-repo/
├── clusters/
│   ├── production/
│   │   ├── apps/                    ← root Application points here
│   │   │   ├── frontend.yaml        ← Application for frontend
│   │   │   ├── backend.yaml         ← Application for backend
│   │   │   ├── monitoring.yaml      ← Application for monitoring stack
│   │   │   └── infrastructure.yaml  ← Application for infra (cert-manager, etc.)
│   │   └── values/                  ← per-cluster Helm values
│   └── staging/
│       └── apps/
└── apps/
    ├── frontend/                    ← actual frontend manifests/chart
    ├── backend/
    └── monitoring/
```

Child Application manifests in `apps/` are thin: they point to the actual workload source (`apps/frontend/`) and define destination, project, and sync policy.

## Hierarchy Design

**Flat hierarchy (1 level deep):**  
One root → many leaf Applications. Simple. Works well up to ~50 applications.

**Two-level hierarchy:**  
Root → category Applications (infrastructure, monitoring, apps) → leaf Applications. Category Applications manage their own subdirectory of leaf Application YAMLs. Useful when different teams own different categories and you want AppProject isolation.

**Three-level hierarchy:**  
Root → environment Applications (prod, staging) → category Applications → leaf Applications. Used for large orgs with separate GitOps repos per environment.

The rule of thumb: add hierarchy only when ownership and blast radius justify it. Each level adds one more indirection to debug when something is out of sync.

## Bootstrap Procedure

The only imperative step in a fully GitOps platform:

```bash
# 1. Install ArgoCD (once per cluster, from pinned manifest)
kubectl create namespace argocd
kubectl apply -n argocd -f https://raw.githubusercontent.com/argoproj/argo-cd/v2.11.0/manifests/install.yaml

# 2. Apply the root Application (once per cluster)
kubectl apply -f gitops-repo/bootstrap/root-application.yaml

# 3. Everything else is managed by ArgoCD from this point forward
```

The `bootstrap/root-application.yaml` file itself lives in Git. The root Application's `destination` points to the ArgoCD namespace and its `source.path` points to the directory of child Application manifests. After step 2, ArgoCD takes over — it syncs the root Application, which creates all child Applications, which sync their own workloads.

Bootstrapping ArgoCD itself (the `install.yaml`) can be managed by the root Application too, using the `argocd` namespace as destination and setting `syncPolicy.syncOptions: [ServerSideApply=true]` to handle the large CRD schemas.

## Cascading Delete with Finalizers

The `resources-finalizer.argocd.argoproj.io` finalizer on the root Application means: when the root Application is deleted, ArgoCD first deletes all child Applications (and waits for them to finish deleting), then removes the root. This prevents orphaned workloads when you decommission a cluster.

Without the finalizer, deleting the root Application leaves all child Applications (and their workloads) running but no longer reconciled — a "ghost fleet" problem.

For child Applications that manage stateful workloads (databases, PVCs), add the finalizer only if you want data to be deleted when the Application is pruned. For stateful workloads, omit the finalizer and handle deletion manually.

## Prune Behavior

`syncPolicy.automated.prune: true` means: if a resource exists in the cluster but is no longer in Git (or the rendered output), ArgoCD deletes it.

For the root Application managing child Applications, prune means: if you remove `frontend.yaml` from the `apps/` directory, ArgoCD deletes the `frontend` Application object. If that Application also has a finalizer, its workload Pods/Deployments are deleted too.

**Prune safety:** ArgoCD will not prune a resource that has the annotation `argocd.argoproj.io/managed-by-cluster-argocd: "false"` or is in a different AppProject than the one the Application belongs to.

## App-of-Apps vs. ApplicationSets

| Dimension | App-of-Apps | ApplicationSets |
|-----------|-------------|-----------------|
| Primary use | Bootstrapping a single cluster | Templating across N clusters |
| Customization per app | Full YAML control per child Application | Template + per-item params |
| Adding a new target | Add a YAML file to the apps/ dir | Add a cluster label or Git directory |
| Requires ArgoCD version | v1.0+ | v2.0+ (ApplicationSet controller) |
| Hierarchy | Natural (nested Applications) | Flat (all generated Applications at same level) |

App-of-Apps and ApplicationSets are complementary. A common production pattern: an App-of-Apps root manages the per-cluster infrastructure (namespaces, RBAC, service meshes), while ApplicationSets manage the actual workload Applications across the fleet.

## Real-World Pattern: Cluster Bootstrapper

```
gitops-repo/
├── bootstrap/
│   └── root.yaml                    ← applied once with kubectl
├── platform/
│   ├── _root.yaml                   ← Application managing platform/apps/
│   └── apps/
│       ├── cert-manager.yaml
│       ├── external-secrets.yaml
│       └── argocd-itself.yaml       ← ArgoCD upgrades managed by GitOps
└── workloads/
    ├── _root.yaml                   ← Application managing workloads/apps/
    └── apps/
        ├── frontend.yaml
        └── backend.yaml
```

`bootstrap/root.yaml` manages both `platform/_root.yaml` and `workloads/_root.yaml`. Those in turn manage their respective subdirectories. The only file you ever `kubectl apply` manually is `bootstrap/root.yaml`, once, at cluster creation.

## Debugging App-of-Apps

When a child Application is OutOfSync or missing:

```bash
# Check root Application sync status
kubectl get app root -n argocd -o jsonpath='{.status.sync.status}'

# List all child Applications and their statuses
kubectl get apps -n argocd -l app.kubernetes.io/instance=root \
  -o custom-columns='NAME:.metadata.name,SYNC:.status.sync.status,HEALTH:.status.health.status'

# Check root Application sync result for specific error
kubectl describe app root -n argocd | grep -A 10 "Sync Result"
```

If the root Application is Synced but a child Application is missing, check that the child Application YAML in Git has `metadata.namespace: argocd` — Applications without a namespace land in `default` where ArgoCD won't find them.

## Checkpoint

You're ready for the next module when you can, without looking anything up:

1. Explain the bootstrap problem that App-of-Apps solves and what the one manual step is that you cannot avoid.
2. Describe what `resources-finalizer.argocd.argoproj.io` on the root Application does and why removing it is dangerous.
3. Explain why child Application manifests must set `metadata.namespace: argocd` and what goes wrong if they don't.
4. Walk through what happens in ArgoCD when you add a new Application YAML file to the Git directory the root Application watches.
5. Explain what `prune: true` on the root Application does and give a scenario where it is essential.
6. Describe the two-tier structure (platform root + workloads root) and explain why running two root Applications is safer than one.
7. Explain what `argocd app sync root --force` does that a normal sync does not, and when you would use it.
8. Describe what happens to child Applications and their workloads if you delete the root Application without the finalizer.

➡ Next: Module 4 — ApplicationSets
