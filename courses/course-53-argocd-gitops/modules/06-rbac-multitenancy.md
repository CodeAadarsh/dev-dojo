# Module 6 — RBAC & Multitenancy

## Why AppProject Exists

By default, an ArgoCD Application can deploy to any namespace on any cluster. In a shared platform cluster, this is a blast-radius problem: a misconfigured Application in team-A's space could deploy to team-B's namespace or pull code from team-B's repo.

AppProject (the `AppProject` CRD) is the ArgoCD primitive for multitenancy. Every Application belongs to exactly one project. The project defines:
- Which source repositories the Application can use
- Which destination clusters and namespaces the Application can deploy to
- Which resource types the Application can manage
- Which roles exist and what they can do within the project

The `default` project has no restrictions. Production platforms should never use the default project for tenant workloads.

## AppProject Anatomy

```yaml
apiVersion: argoproj.io/v1alpha1
kind: AppProject
metadata:
  name: team-alpha
  namespace: argocd
spec:
  description: "Team Alpha — frontend services"

  # Source: which repos Applications in this project can use
  sourceRepos:
    - https://github.com/myorg/team-alpha-apps.git
    - https://github.com/myorg/shared-charts.git
    # - '*'   ← NEVER in production; allows any repo

  # Destinations: which cluster+namespace combinations are allowed
  destinations:
    - server: https://kubernetes.default.svc
      namespace: team-alpha-*         # glob supported
    - server: https://kubernetes.default.svc
      namespace: team-alpha-prod

  # Cluster-scoped resource kinds this project CANNOT manage
  clusterResourceBlacklist:
    - group: '*'
      kind: '*'           # block ALL cluster-scoped resources

  # Namespace-scoped resource kinds this project CANNOT manage
  namespaceResourceBlacklist:
    - group: ''
      kind: ResourceQuota  # team cannot change their own quotas

  # Only these namespace-scoped kinds are allowed (whitelist takes precedence over blacklist)
  # namespaceResourceWhitelist:
  #   - group: 'apps'
  #     kind: Deployment

  # Roles within the project
  roles:
    - name: developer
      description: "Read/sync access for team developers"
      policies:
        - p, proj:team-alpha:developer, applications, get, team-alpha/*, allow
        - p, proj:team-alpha:developer, applications, sync, team-alpha/*, allow
      groups:
        - team-alpha-developers     # maps to an OIDC group claim
    - name: readonly
      description: "Read-only view access"
      policies:
        - p, proj:team-alpha:readonly, applications, get, team-alpha/*, allow
      groups:
        - team-alpha-stakeholders
```

## Source Repository Restrictions

The `sourceRepos` list is authoritative. If an Application in `team-alpha` tries to use a repo not in this list, the sync fails at the Repo Server stage with a "repository not permitted" error.

Use wildcards carefully:
- `*` — any repo (avoid in production)
- `https://github.com/myorg/*` — any repo in your org (acceptable for teams with their own GitHub org)
- `ssh://git@github.com:myorg/team-alpha-apps.git` — exact repo (most restrictive, recommended)

Shared Helm chart repos (ingress-nginx, cert-manager) are typically added to a `platform` project that the platform team controls.

## Destination Restrictions

The `destinations` list controls where Applications can deploy. Each entry has a `server` (cluster API URL) and `namespace` (can use glob `*`).

```yaml
destinations:
  - server: '*'              # any cluster...
    namespace: 'team-alpha'  # ...but only this namespace
```

The `argocd.argoproj.io/managed-by` namespace label ties a namespace to a project:
```bash
kubectl label namespace team-alpha \
  argocd.argoproj.io/managed-by=team-alpha-project
```

With this label, ArgoCD refuses to deploy into `team-alpha` from any Application that doesn't belong to `team-alpha-project`. This prevents an Application in `team-bravo` project from deploying to `team-alpha` namespace even if the destination is technically permitted by the project spec.

## Cluster Resource Restrictions

By default, AppProjects block cluster-scoped resources (ClusterRole, ClusterRoleBinding, Namespace, CRD) unless explicitly permitted via `clusterResourceWhitelist`.

```yaml
clusterResourceWhitelist:
  - group: ''
    kind: Namespace          # allow creating namespaces
  - group: 'rbac.authorization.k8s.io'
    kind: ClusterRoleBinding # allow binding cluster roles
```

The common production policy: tenant projects have an empty `clusterResourceWhitelist` (all cluster-scoped resources blocked). The platform project has an explicit whitelist for infrastructure resources.

## ArgoCD RBAC Policy

ArgoCD's RBAC is defined in the `argocd-rbac-cm` ConfigMap. It uses the Casbin policy format:

```
p, <subject>, <resource>, <action>, <object>, <allow|deny>
g, <user/group>, <role>
```

Built-in roles: `role:admin` (full access), `role:readonly` (read-only on everything).

```
# argocd-rbac-cm ConfigMap data:
policy.default: role:readonly      # everyone gets readonly by default
policy.csv: |
  p, role:developer, applications, sync, */*, allow
  p, role:developer, applications, get, */*, allow
  g, myorg:platform-team, role:admin
  g, myorg:developers, role:developer
```

**Subject types:**
- Local account: `admin`, `ops-user`
- SSO user (via Dex): `user@example.com`
- SSO group (via Dex): `myorg:platform-team`

**Actions:** `get`, `create`, `update`, `delete`, `sync`, `override`, `action`

**Resources:** `applications`, `applicationsets`, `clusters`, `repositories`, `certificates`, `accounts`, `gpgkeys`, `logs`, `exec`, `projects`

**Object pattern:** `<project>/<application-name>` for applications, or `*` for wildcards.

## SSO with Dex

Dex is the OIDC bridge that connects external identity providers to ArgoCD's JWT-based auth.

**Configure Dex in `argocd-cm`:**
```yaml
data:
  dex.config: |
    connectors:
      - type: github
        id: github
        name: GitHub
        config:
          clientID: $oidc.github.clientID
          clientSecret: $oidc.github.clientSecret
          orgs:
            - name: myorg
              teams:
                - platform-team
                - developers
```

The `$oidc.github.clientID` syntax references a key from the `argocd-secret` Secret (not the ConfigMap). This prevents secrets from being stored in ConfigMap plaintext.

**What happens at login:**
1. User clicks "Login via GitHub" → ArgoCD redirects to Dex
2. Dex redirects to GitHub OAuth
3. GitHub authenticates, returns user info + team membership
4. Dex issues a JWT with `groups: ["myorg:platform-team"]`
5. ArgoCD API Server receives JWT, reads `groups` claim
6. RBAC policy maps `myorg:platform-team` → `role:admin`

**Without Dex (direct OIDC):**
You can configure ArgoCD to accept JWTs from any OIDC provider directly (bypassing Dex) using `oidc.config` in `argocd-cm`. This requires the OIDC provider to issue tokens ArgoCD can validate directly.

## Project Roles and Automation

Project roles are for automation tokens, not for human SSO users (those use `groups`).

```yaml
roles:
  - name: ci-deploy
    description: "CI/CD system deploy access"
    policies:
      - p, proj:team-alpha:ci-deploy, applications, sync, team-alpha/*, allow
      - p, proj:team-alpha:ci-deploy, applications, get, team-alpha/*, allow
```

Generate a JWT token for the role:
```bash
argocd proj role create-token team-alpha ci-deploy --expires-in 24h
```

The CI system uses this token to call `argocd app sync` without needing a human login. Tokens are scoped to the project role's permissions — a compromised CI token cannot affect other projects.

## Namespace Isolation Anti-Patterns

**Anti-pattern 1: `destination.namespace: *` in production projects**  
Any Application in that project can deploy to any namespace, including system namespaces.

**Anti-pattern 2: Using `default` project for tenant workloads**  
The default project has no source/destination restrictions. Any Application in it can touch anything.

**Anti-pattern 3: Storing project role tokens in Git**  
Tokens in Git are visible to everyone with repo access. Use Sealed Secrets or External Secrets Operator to store automation tokens (see Module 7).

**Anti-pattern 4: Broad `clusterResourceWhitelist`**  
Allowing `{group: '*', kind: '*'}` lets a tenant's Application create ClusterRoles and escalate privileges across the cluster.

## Auditing Project Boundaries

```bash
# List all AppProjects and their source repos
kubectl get appproject -n argocd -o jsonpath='{range .items[*]}{.metadata.name}{"\t"}{.spec.sourceRepos}{"\n"}{end}'

# Check which Applications are in which project
kubectl get app -n argocd -o jsonpath='{range .items[*]}{.metadata.name}{"\t"}{.spec.project}{"\n"}{end}'

# See current RBAC policy
kubectl get cm argocd-rbac-cm -n argocd -o jsonpath='{.data.policy\.csv}'
```

## Debugging RBAC & Multitenancy

| Symptom | Likely cause | Fix |
|---------|-------------|-----|
| Application sync fails with "repository not permitted" | The Application's source repo is not listed in the AppProject's `sourceRepos` | Add the repo URL to the AppProject `sourceRepos` list |
| Application sync fails with "namespace not permitted" | The destination namespace is not covered by any entry in AppProject `destinations` | Add `{server: ..., namespace: <namespace>}` to `destinations` |
| Application sync fails with "resource kind not permitted" | The AppProject has a `clusterResourceBlacklist` blocking the resource kind | Add the kind to `clusterResourceWhitelist` or move to the platform project |
| User can log in via SSO but has no access to applications | RBAC policy `g` rule doesn't map the user's OIDC group to an ArgoCD role | Check `kubectl get cm argocd-rbac-cm -n argocd -o jsonpath='{.data.policy\.csv}'` for the group mapping |
| All users get `role:admin` unexpectedly | `policy.default` in `argocd-rbac-cm` is set to `role:admin` | Set `policy.default: role:readonly` |
| Dex login redirects fail with CSRF or redirect_uri errors | ArgoCD's `url` in `argocd-cm` doesn't match the OAuth app's registered redirect URI | Align `server.host` or `url` in `argocd-cm` with the GitHub OAuth app's callback URL |
| CI token expired mid-pipeline | Project role token TTL is too short | Generate a longer-lived token with `--expires-in 72h` or use a service account with a Kubernetes Secret-based token |

### Diagnose each

```bash
# What RBAC policy is currently active?
kubectl get cm argocd-rbac-cm -n argocd -o jsonpath='{.data.policy\.csv}'

# Which projects have unrestricted source repos?
kubectl get appproject -n argocd -o json \
  | jq '.items[] | select(.spec.sourceRepos[] == "*") | .metadata.name'

# What is the current user's effective permissions?
argocd account get-user-info

# Which Applications belong to which project?
kubectl get app -n argocd \
  -o custom-columns='NAME:.metadata.name,PROJECT:.spec.project,SYNC:.status.sync.status'
```

## Checkpoint

You're ready for the next module when you can, without looking anything up:

1. Explain what an AppProject restricts and name the four dimensions it controls.
2. Describe what happens when an Application in `team-alpha` project tries to sync to a namespace not listed in that project's `destinations`.
3. Explain what the `argocd.argoproj.io/managed-by` label on a namespace does, beyond what AppProject destinations alone provide.
4. Write the Casbin policy line that allows the group `myorg:developers` to sync Applications in any project.
5. Explain the difference between project roles (with tokens) and SSO groups, and give the correct use case for each.
6. Describe the full Dex login flow: what happens from "click Login via GitHub" to ArgoCD granting access.
7. Explain the security risk of `{group: '*', kind: '*'}` in `clusterResourceWhitelist` and what an attacker could do with it.
8. Describe three namespace isolation anti-patterns and the specific blast-radius consequence of each.

➡ Next: Module 7 — Secrets with ArgoCD
