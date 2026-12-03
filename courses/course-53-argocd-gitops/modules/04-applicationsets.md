# Module 4 — ApplicationSets

## What ApplicationSets Solve

App-of-Apps requires manually adding a YAML file per new application or cluster. ApplicationSets automate this: a single ApplicationSet manifest generates N Application objects from a template + a generator. Add a cluster label → a new Application appears. Add a directory to Git → a new Application appears.

The ApplicationSet controller runs as a separate Deployment (`argocd-applicationset-controller`) and watches ApplicationSet resources.

## ApplicationSet Structure

```yaml
apiVersion: argoproj.io/v1alpha1
kind: ApplicationSet
metadata:
  name: fleet-apps
  namespace: argocd
spec:
  generators:
    - <generator-type>
  template:
    metadata:
      name: '{{cluster-name}}-app'
      labels:
        app.kubernetes.io/managed-by: argocd-applicationset
    spec:
      project: default
      source:
        repoURL: https://github.com/myorg/app.git
        targetRevision: HEAD
        path: 'charts/app'
      destination:
        server: '{{cluster-url}}'
        namespace: 'app-{{env}}'
      syncPolicy:
        automated:
          prune: true
          selfHeal: true
```

Anything in `{{double-braces}}` is a template parameter replaced by the generator output.

## Cluster Generator

The cluster generator reads cluster entries from ArgoCD's cluster secret store (the `cluster` type Secrets in the `argocd` namespace).

```yaml
generators:
  - clusters:
      selector:
        matchLabels:
          env: production     # only clusters with this label
      values:
        region: '{{metadata.annotations.topology.kubernetes.io/region}}'
```

For each matching cluster, the generator provides:
- `{{name}}` — the cluster name as registered in ArgoCD
- `{{server}}` — the cluster API server URL
- `{{metadata.labels.<key>}}` — any label on the cluster Secret
- `{{metadata.annotations.<key>}}` — any annotation on the cluster Secret
- `{{values.<key>}}` — computed values using `values:` stanza (supports parameter templates)

**Registering clusters:**
```bash
argocd cluster add kind-dojo --label env=production --label region=us-east-1
```
This creates a Secret in the `argocd` namespace with the cluster credentials and labels.

**The in-cluster entry** (`https://kubernetes.default.svc`) is registered automatically and always present. It has no labels by default; you add them with:
```bash
kubectl label secret -n argocd \
  $(kubectl get secret -n argocd -l argocd.argoproj.io/secret-type=cluster \
    -o jsonpath='{.items[0].metadata.name}') \
  env=production
```

## Git Directory Generator

Generates one Application per subdirectory in a Git repo path. Ideal for monorepos where each team owns a directory.

```yaml
generators:
  - git:
      repoURL: https://github.com/myorg/apps.git
      revision: HEAD
      directories:
        - path: 'teams/*'           # glob: one app per teams/XXX directory
        - path: 'teams/deprecated'
          exclude: true             # skip this one
```

For a repo structure like:
```
teams/
  frontend/
  backend/
  data-platform/
  deprecated/      ← excluded
```

This generates Applications: `teams-frontend`, `teams-backend`, `teams-data-platform`.

The generator provides:
- `{{path}}` — the full directory path (`teams/frontend`)
- `{{path.basename}}` — just the last segment (`frontend`)
- `{{path.basenameNormalized}}` — lowercased, `-` for special chars

## Matrix Generator

Combines two generators as a Cartesian product. Every (generator-A item) × (generator-B item) becomes one Application.

```yaml
generators:
  - matrix:
      generators:
        - clusters:
            selector:
              matchLabels:
                env: production
        - git:
            repoURL: https://github.com/myorg/apps.git
            revision: HEAD
            directories:
              - path: 'apps/*'
```

For 10 production clusters × 5 app directories → 50 generated Applications.

The matrix generator passes through all parameters from both sub-generators. If both generators produce a `name` parameter, prefix them in the template: `{{cluster-name}}-{{path.basename}}`.

**Warning:** Matrix generators scale combinatorially. 20 clusters × 20 directories = 400 Applications. At that scale, ensure your Application Controller has enough shards to reconcile them.

## Pull Request Generator

Generates one Application per open pull request in a Git repository. Used for preview environments.

```yaml
generators:
  - pullRequest:
      github:
        owner: myorg
        repo: frontend
        tokenRef:
          secretName: github-token
          secretKey: token
        labels:
          - preview           # only PRs with this label
      requeueAfterSeconds: 60
```

For each matching PR, the generator provides:
- `{{number}}` — PR number
- `{{branch}}` — source branch name
- `{{branch-slug}}` — branch name normalized for Kubernetes names
- `{{head-sha}}` — commit SHA (useful for pinning image tags)

**Common pattern:** Deploy the PR's Docker image (tagged by `{{head-sha}}`) to namespace `preview-{{number}}` on a staging cluster. When the PR closes, ArgoCD's prune removes the Application and its namespace.

## Template Patch

For cases where most Applications share the same template but a few need different settings:

```yaml
generators:
  - git:
      ...
      files:
        - path: 'apps/**/config.json'   # per-app config file
```

With `files:` instead of `directories:`, each file generates one entry with its parsed JSON/YAML contents as parameters. This lets teams own their own config file without touching the ApplicationSet itself.

## Sync Policy at the ApplicationSet Level

The ApplicationSet `spec.syncPolicy` governs how the ApplicationSet controller creates/deletes generated Applications, not how those Applications sync their workloads.

```yaml
spec:
  syncPolicy:
    preserveResourcesOnDeletion: true  # don't delete workloads when ApplicationSet is deleted
  # This is DIFFERENT from the template's syncPolicy which governs app sync
  template:
    spec:
      syncPolicy:
        automated:
          prune: true
```

`preserveResourcesOnDeletion: true` is a safety net for production: deleting the ApplicationSet itself won't cascade-delete 50 clusters worth of workloads.

## Progressive Sync (ApplicationSet v0.4+)

By default, ApplicationSets apply changes to all generated Applications simultaneously. Progressive sync adds rollout ordering — update staging clusters first, wait for health, then update production clusters.

```yaml
spec:
  strategy:
    type: RollingSync
    rollingSync:
      steps:
        - matchExpressions:
            - key: env
              operator: In
              values: [staging]
        - matchExpressions:
            - key: env
              operator: In
              values: [production]
          maxUpdate: 25%     # update 25% of production apps at a time
```

Each step waits for all Applications in the previous step to reach `Synced+Healthy` before proceeding.

## Debugging ApplicationSets

```bash
# Check ApplicationSet status
kubectl get applicationset fleet-apps -n argocd -o jsonpath='{.status.conditions}'

# List generated Applications and see which generator created each
kubectl get apps -n argocd -l app.kubernetes.io/managed-by=argocd-applicationset

# Check ApplicationSet controller logs for generation errors
kubectl logs -n argocd deployment/argocd-applicationset-controller \
  | grep -E "error|Error|generating|generated"

# Dry-run generation (see what would be created without applying)
argocd appset generate fleet-apps   # requires argocd CLI
```

**Common issues:**
- Template name collision: two generators produce the same Application name. Add a unique component from each generator to the name template.
- Label selector too broad: cluster generator matches clusters you didn't intend. Always test with `--dry-run` or `argocd appset generate`.
- Git directory generator not finding directories: check the glob pattern and that the repo revision (`HEAD` vs. a branch name) is correct.

## Checkpoint

You're ready for the next module when you can, without looking anything up:

1. Explain the difference between App-of-Apps and ApplicationSets and name a scenario where ApplicationSets have a clear advantage.
2. Describe what the cluster generator does and how it decides which clusters to generate Applications for.
3. Explain what the matrix generator combines and give the fleet-standard pattern of generators for a 50-cluster deployment.
4. Explain what happens to generated Applications when the ApplicationSet itself is deleted (with and without `preserveResourcesOnDeletion`).
5. Describe what Progressive Syncs (sync policy with `stages`) enable and name the safety check each stage waits for.
6. Explain what a template name collision is, why it happens with the matrix generator, and how to avoid it.
7. Walk through what the git directory generator does when you add a new directory to the monitored repo path.
8. Explain the difference between `syncPolicy.applicationsSync: create-update` and `create-update-delete` on an ApplicationSet.
9. Describe how you would use ApplicationSet cluster labels to target only production clusters in a 100-cluster fleet.

➡ Next: Module 5 — Sync Waves & Hooks
