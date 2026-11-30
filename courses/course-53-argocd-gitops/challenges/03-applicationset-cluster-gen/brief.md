# ApplicationSet — Cluster Generator

The platform team manages 40 clusters. For each cluster, they need to deploy a standard guestbook application. Creating 40 Application manifests by hand is not scalable — and when cluster 41 joins, someone has to remember to add a 41st manifest.

ApplicationSets solve this with the **cluster generator**: label a cluster, and ArgoCD generates an Application for it automatically. Remove the label, and the Application is pruned. This is the fundamental fleet management pattern.

## Context

`setup.sh` has:
1. Installed ArgoCD in `dojo-argocd`
2. Labeled the in-cluster cluster Secret with `dojo=fleet`
3. Created the `dojo-fleet-guestbook` namespace

The in-cluster cluster Secret is in the `dojo-argocd` namespace, labeled `argocd.argoproj.io/secret-type=cluster`. ArgoCD's ApplicationSet controller reads these Secrets when evaluating cluster generators.

## Mission

Create an ApplicationSet named `fleet-apps` in `dojo-argocd` that:
1. Uses the `clusters` generator with `selector.matchLabels: {dojo: fleet}`
2. Names each generated Application `{{name}}-guestbook` (where `{{name}}` is the cluster name)
3. Sources each Application from `https://github.com/argoproj/argocd-example-apps.git`, path `guestbook`
4. Deploys to namespace `dojo-fleet-guestbook` on the matched cluster

## ApplicationSet Template

```yaml
apiVersion: argoproj.io/v1alpha1
kind: ApplicationSet
metadata:
  name: fleet-apps
  namespace: dojo-argocd
spec:
  generators:
    - clusters:
        selector:
          matchLabels:
            dojo: fleet
  template:
    metadata:
      name: '{{name}}-guestbook'
      labels:
        app.kubernetes.io/managed-by: argocd-applicationset
    spec:
      project: default
      source:
        repoURL: https://github.com/argoproj/argocd-example-apps.git
        targetRevision: HEAD
        path: guestbook
      destination:
        server: '{{server}}'
        namespace: dojo-fleet-guestbook
      syncPolicy:
        syncOptions:
          - CreateNamespace=true
```

## Understanding the Parameters

The cluster generator provides these parameters for each matching cluster:
- `{{name}}` — the cluster name (from the Secret's `data.name` field)
- `{{server}}` — the cluster API server URL (from the Secret's `data.server` field)
- `{{metadata.labels.<key>}}` — any label on the cluster Secret

Inspect the in-cluster cluster Secret:
```bash
# Find the cluster Secret name
SECRET=$(kubectl get secret -n dojo-argocd \
  -l argocd.argoproj.io/secret-type=cluster \
  -o jsonpath='{.items[0].metadata.name}')

# See its contents
kubectl get secret "$SECRET" -n dojo-argocd -o jsonpath='{.data.name}' | base64 -d
kubectl get secret "$SECRET" -n dojo-argocd -o jsonpath='{.data.server}' | base64 -d
kubectl get secret "$SECRET" -n dojo-argocd -o jsonpath='{.metadata.labels}'
```

## Apply and Verify Generation

```bash
kubectl apply -f fleet-apps-applicationset.yaml

# Check the ApplicationSet was accepted
kubectl get applicationset fleet-apps -n dojo-argocd

# After a few seconds, check generated Applications
kubectl get app -n dojo-argocd -l app.kubernetes.io/managed-by=argocd-applicationset
```

## Verify

```bash
bash courses/course-53-argocd-gitops/challenges/03-applicationset-cluster-gen/verify.sh
```
