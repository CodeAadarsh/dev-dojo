# AppProject Lockdown

A platform team onboarded a new tenant with a copy-paste AppProject configuration. The person who set it up used `sourceRepos: ['*']` and `destinations: [{server:'*', namespace:'*'}]` as a "temporary" measure to get them unblocked quickly. That was 6 weeks ago. The project is still wide open.

A permissive AppProject is a blast-radius problem: any Application in this project can pull malicious code from any Git repo (including attacker-controlled repos), and deploy it to any namespace — including `kube-system`, `argocd`, or other tenants' namespaces. It also allows cluster-scoped resources like `ClusterRole` and `ClusterRoleBinding`, meaning a compromised Application could escalate its own privileges across the cluster.

## Current Overly Permissive State (What setup.sh Creates)

```yaml
spec:
  sourceRepos:
    - '*'                     # ANY git repo
  destinations:
    - server: '*'             # ANY cluster
      namespace: '*'          # ANY namespace
  clusterResourceWhitelist:
    - group: '*'
      kind: '*'               # ALL cluster-scoped resources
```

## Target Restricted State

You must edit the `team-unrestricted` AppProject to:

```yaml
spec:
  sourceRepos:
    - 'https://github.com/dojo-org/team-app.git'   # ONLY this repo
  destinations:
    - server: 'https://kubernetes.default.svc'      # in-cluster only
      namespace: 'dojo-team'                        # ONLY this namespace
  clusterResourceBlacklist:                         # block ALL cluster-scoped resources
    - group: '*'
      kind: '*'
```

## Mission

Edit the `team-unrestricted` AppProject in the `dojo-argocd` namespace to match the target state.

| Check | Required Value |
|-------|---------------|
| `spec.sourceRepos[0]` | `https://github.com/dojo-org/team-app.git` |
| `spec.destinations[0].server` | `https://kubernetes.default.svc` |
| `spec.destinations[0].namespace` | `dojo-team` |
| `clusterResourceWhitelist[0]` | must NOT be `{group:'*', kind:'*'}` |

## Approaches

**Edit directly with kubectl:**
```bash
kubectl edit appproject team-unrestricted -n dojo-argocd
```

**Apply a full replacement:**
```bash
kubectl apply -n dojo-argocd -f - <<EOF
apiVersion: argoproj.io/v1alpha1
kind: AppProject
metadata:
  name: team-unrestricted
  namespace: dojo-argocd
spec:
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

## Why These Controls Matter

**sourceRepos restriction:** Prevents a team's CI pipeline (which has the ArgoCD project token) from accidentally or maliciously deploying from an arbitrary repo. Even if the CI token is stolen, the attacker can only deploy from the approved repo.

**destination restriction:** A namespace-scoped destination means even a misconfigured Application can't reach `kube-system` or another team's namespace. The `argocd.argoproj.io/managed-by` label on the destination namespace enforces this at the ArgoCD API Server level (independent of AppProject).

**clusterResourceBlacklist:** Without this, an Application in the project could create `ClusterRole` + `ClusterRoleBinding` resources and grant itself (or any service account) `cluster-admin`. Blocking all cluster-scoped resources removes the privilege escalation surface entirely.

## Verify

```bash
bash courses/course-53-argocd-gitops/challenges/02-appproject-lockdown/verify.sh
```
