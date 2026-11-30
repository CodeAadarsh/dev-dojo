# Solution — ApplicationSet Cluster Generator

## Full ApplicationSet Manifest

```bash
kubectl apply -n dojo-argocd -f - <<'EOF'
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
EOF
```

## What Happens After Apply

1. ApplicationSet controller reads the ApplicationSet spec
2. It queries all Secrets in `dojo-argocd` namespace with label `argocd.argoproj.io/secret-type=cluster`
3. It filters by `matchLabels: {dojo: fleet}` — finds the in-cluster Secret
4. It renders the template with `{{name}}` = cluster name and `{{server}}` = cluster API URL
5. It creates the generated Application in `dojo-argocd`

## Watch Generation

```bash
# Watch the ApplicationSet controller log
kubectl logs -n dojo-argocd deployment/argocd-applicationset-controller -f | grep -i fleet

# See generated Applications appear
kubectl get app -n dojo-argocd -l app.kubernetes.io/managed-by=argocd-applicationset -w
```

## Fleet Scaling: Add a Second Cluster

```bash
# When a new cluster joins the fleet, label its cluster Secret:
NEW_CLUSTER_SECRET="<new-cluster-secret-name>"
kubectl label secret "$NEW_CLUSTER_SECRET" -n dojo-argocd dojo=fleet

# Within seconds, a new Application is generated automatically — no manifest changes needed
kubectl get app -n dojo-argocd -l app.kubernetes.io/managed-by=argocd-applicationset
```

## Why spec.generators[0].clusters Instead of spec.generators[0].list

The clusters generator reads live cluster Secrets — it's dynamic. When you add a cluster or change its labels, the ApplicationSet automatically reconciles.

The list generator hardcodes cluster URLs in the ApplicationSet itself. It requires a Git commit to add a new cluster. The clusters generator requires only a label change on the cluster Secret.

For large fleets (20+ clusters), the clusters generator combined with automated cluster registration (via ArgoCD's cluster API or Terraform provider) is the standard pattern.
