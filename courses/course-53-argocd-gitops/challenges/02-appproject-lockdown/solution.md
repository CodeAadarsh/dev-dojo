# Solution — AppProject Lockdown

## Full Corrected AppProject

```bash
kubectl apply -n dojo-argocd -f - <<'EOF'
apiVersion: argoproj.io/v1alpha1
kind: AppProject
metadata:
  name: team-unrestricted
  namespace: dojo-argocd
  annotations:
    dojo.io/challenge: "02-appproject-lockdown"
    dojo.io/note: "Hardened per security review."
spec:
  description: "Team app project — source and destination restricted"
  sourceRepos:
    - https://github.com/dojo-org/team-app.git
  destinations:
    - server: https://kubernetes.default.svc
      namespace: dojo-team
  clusterResourceBlacklist:
    - group: '*'
      kind: '*'
EOF
```

## What Changed

| Field | Before | After |
|-------|--------|-------|
| `sourceRepos[0]` | `*` | `https://github.com/dojo-org/team-app.git` |
| `destinations[0].server` | `*` | `https://kubernetes.default.svc` |
| `destinations[0].namespace` | `*` | `dojo-team` |
| `clusterResourceWhitelist` | `[{group:'*',kind:'*'}]` | removed |
| `clusterResourceBlacklist` | absent | `[{group:'*',kind:'*'}]` |

## Verifying Restrictions Are Enforced

Create a test Application that tries to violate the restrictions:
```bash
# This should FAIL (wrong repo)
kubectl apply -n dojo-argocd -f - <<EOF
apiVersion: argoproj.io/v1alpha1
kind: Application
metadata:
  name: violating-app
  namespace: dojo-argocd
spec:
  project: team-unrestricted
  source:
    repoURL: https://github.com/argoproj/argocd-example-apps.git
    targetRevision: HEAD
    path: guestbook
  destination:
    server: https://kubernetes.default.svc
    namespace: dojo-team
EOF
# ArgoCD will reject this at sync time with:
# "application repo https://github.com/argoproj/argocd-example-apps.git is not permitted"
```

## Context: Why AppProject Exists

ArgoCD's default project has no restrictions. For a shared platform cluster, the AppProject is the boundary between tenants. Without it, a compromised CI token for team-A can deploy to any namespace and manage any resource type.

The key insight: AppProject restrictions are enforced by the ArgoCD API Server before the Application Controller attempts a sync. The error surfaces at sync time, before any resource touches the target cluster.
