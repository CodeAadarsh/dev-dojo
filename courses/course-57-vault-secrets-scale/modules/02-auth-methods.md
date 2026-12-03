# Auth Methods: Kubernetes, AppRole, AWS IAM, JWT/OIDC

> **Module 02 · Course 57** — An auth method is how a client proves its identity to Vault and obtains a token. The token's policies determine what that client can read or write. This module covers every auth method deployed in real Kubernetes clusters, with the token lifecycle that keeps credentials short-lived and auto-renewing.

---

## Auth Method Concepts

```
Client  ──── credentials ────▶  Auth Method
                                   │
                              verification
                                   │
                              Token issuance
                                   │
                              ┌────▼────────────────────┐
                              │  Token                  │
                              │  policies: [app-policy] │
                              │  ttl: 1h                │
                              │  renewable: true        │
                              │  accessor: acc_abc123   │
                              └─────────────────────────┘
```

Every auth method maps external identity (K8s ServiceAccount, IAM role, LDAP group) to one or more Vault policies. The policies are HCL files that grant `capabilities` on `path` patterns.

```hcl
# Example policy: app-policy.hcl
path "secret/data/app/*" {
  capabilities = ["read", "list"]
}
path "database/creds/app-role" {
  capabilities = ["read"]
}
path "auth/token/renew-self" {
  capabilities = ["update"]
}
```

---

## Kubernetes Auth Method

The most common auth method in K8s environments. A pod presents its projected ServiceAccount JWT token to Vault's login endpoint. Vault verifies the JWT signature against the cluster's API server (or JWKS endpoint), checks the token's `sub` (namespace/service-account name), and issues a Vault token if the SA matches a configured role.

### Configuration

```bash
# 1. Enable the auth method
vault auth enable kubernetes

# 2. Configure: tell Vault where the K8s API server is
#    and give it the CA cert to verify SA JWTs
vault write auth/kubernetes/config \
  kubernetes_host="https://kubernetes.default.svc.cluster.local:443" \
  kubernetes_ca_cert=@/var/run/secrets/kubernetes.io/serviceaccount/ca.crt \
  token_reviewer_jwt="$(cat /var/run/secrets/kubernetes.io/serviceaccount/token)"
  # token_reviewer_jwt is the token Vault uses to call the K8s TokenReview API
  # In 1.21+ clusters with projected tokens, omit this — Vault uses its own SA token

# 3. Create a role: bind a K8s SA to a Vault policy
vault write auth/kubernetes/role/my-app \
  bound_service_account_names=my-app \
  bound_service_account_namespaces=production \
  policies=app-policy \
  ttl=1h
```

### How a Pod Logs In

```bash
# Inside a pod's init container or sidecar:
JWT=$(cat /var/run/secrets/kubernetes.io/serviceaccount/token)
VAULT_TOKEN=$(vault write -field=token auth/kubernetes/login \
  role=my-app \
  jwt="$JWT")
```

Vault's K8s auth flow:

```
Pod                        Vault                     K8s API Server
 │                           │                            │
 ├── POST /auth/kubernetes/  │                            │
 │   login (jwt=<SA token>)  │                            │
 │                           │                            │
 │                           ├── TokenReview API ────────▶│
 │                           │   verify JWT               │
 │                           │◀── verified: ns/sa ────────│
 │                           │
 │                           ├── check: does role "my-app"
 │                           │   allow this ns + sa?
 │                           │
 │◀── Vault token ───────────│
 │    policies: [app-policy] │
 │    ttl: 1h                │
```

### Projected Tokens (K8s 1.21+)

Modern K8s clusters issue projected service account tokens — short-lived JWTs with an audience claim. Vault 1.9+ can verify these without needing a `token_reviewer_jwt`:

```bash
vault write auth/kubernetes/config \
  kubernetes_host="https://kubernetes.default.svc.cluster.local:443" \
  kubernetes_ca_cert=@/var/run/secrets/kubernetes.io/serviceaccount/ca.crt
  # Vault uses its own SA token for TokenReview — no extra config needed
```

---

## AppRole Auth Method

AppRole is designed for machine-to-machine auth where there is no K8s SA token. It uses two pieces of credential: a `role_id` (not secret, can be baked into an image or config) and a `secret_id` (secret, delivered at deploy time by a secrets bootstrap process).

```
Deployment pipeline  ──── secret_id (one-use, 10m TTL) ──▶  Pod init container
                                                                │
Image/ConfigMap      ──── role_id (non-secret) ───────────────▶│
                                                                │
                                                           vault write auth/approle/login
                                                           role_id=<id>
                                                           secret_id=<id>
                                                                │
                                                           Vault token
```

### Configuration

```bash
vault auth enable approle

vault write auth/approle/role/my-app \
  policies=app-policy \
  secret_id_ttl=10m \
  secret_id_num_uses=1 \
  token_ttl=1h \
  token_max_ttl=4h

# Get the role_id (non-secret, stable)
vault read auth/approle/role/my-app/role-id
# role_id: 12345678-...

# Generate a one-use secret_id (inject at deploy time)
vault write -f auth/approle/role/my-app/secret-id
# secret_id: abcdef-...  (expires in 10m, single use)
```

### Response Wrapping for secret_id

The secret_id should never be passed in plaintext through CI/CD logs. Response wrapping generates a single-use token that wraps the actual secret_id:

```bash
# Pipeline generates a wrapped token (not the secret_id itself)
WRAPPED=$(vault write -field=wrapping_token -wrap-ttl=5m -f \
  auth/approle/role/my-app/secret-id)
# WRAPPED is a wrapping token, not the secret_id

# Pod init container unwraps it (single-use)
SECRET_ID=$(vault unwrap -field=secret_id $WRAPPED)
```

---

## AWS IAM Auth Method

For workloads on EC2, ECS, Lambda, or EKS without projected SA tokens. Vault verifies the AWS caller's identity by calling `sts:GetCallerIdentity` on behalf of the client.

```bash
vault auth enable aws

vault write auth/aws/config/client \
  access_key=<vault-iam-key> \
  secret_key=<vault-iam-secret> \
  region=us-east-1

# Create a role bound to an IAM role ARN
vault write auth/aws/role/my-ec2-role \
  auth_type=iam \
  bound_iam_principal_arn="arn:aws:iam::123456789:role/my-ec2-role" \
  policies=app-policy \
  ttl=1h
```

The client generates a signed `GetCallerIdentity` request and sends it to Vault. Vault executes the request and verifies the returned ARN matches the bound principal.

---

## JWT/OIDC Auth Method

For CI/CD systems (GitHub Actions, GitLab, Dagger) that issue OIDC tokens, and for services with existing OIDC identities.

```bash
vault auth enable jwt

# Configure with OIDC discovery URL (fetches JWKS automatically)
vault write auth/jwt/config \
  oidc_discovery_url="https://token.actions.githubusercontent.com" \
  bound_issuer="https://token.actions.githubusercontent.com"

# Create a role for GitHub Actions
vault write auth/jwt/role/github-actions \
  role_type=jwt \
  bound_audiences="https://github.com/my-org" \
  user_claim=sub \
  bound_claims_type=glob \
  bound_claims='{"sub":"repo:my-org/my-repo:ref:refs/heads/main"}' \
  policies=deploy-policy \
  ttl=15m
```

GitHub Actions workflow:

```yaml
jobs:
  deploy:
    permissions:
      id-token: write
    steps:
      - name: Get Vault token
        run: |
          JWT=$(curl -s -H "Authorization: bearer $ACTIONS_ID_TOKEN_REQUEST_TOKEN" \
            "$ACTIONS_ID_TOKEN_REQUEST_URL&audience=https://github.com/my-org" \
            | python3 -c "import sys,json; print(json.load(sys.stdin)['value'])")
          VAULT_TOKEN=$(vault write -field=token auth/jwt/login \
            role=github-actions jwt="$JWT")
```

---

## Token TTLs and Renewals

Vault tokens have three time values:

| Field | Meaning |
|-------|---------|
| `ttl` | Current remaining lifetime |
| `explicit_max_ttl` | Hard ceiling — can never be renewed past this |
| `creation_max_ttl` | Max lifetime from creation time |

```bash
# Check token info
vault token lookup

# Key:          Value
# ttl           55m10s        ← renewing keeps extending this
# explicit_max_ttl  4h0m0s   ← cannot go past this no matter what
# renewable     true

# Renew before expiry (extend by default increment or explicit duration)
vault token renew
vault token renew -increment=2h

# Revoke a token explicitly
vault token revoke <token>
# This also revokes all tokens created by this token (a token tree)
```

Vault Agent handles renewals automatically — it renews the token when it reaches 2/3 of its TTL, retrying with backoff on failure. If the token expires before renewal, the agent re-authenticates and gets a new token.

---

## Token Types

| Type | Use case |
|------|----------|
| **Service** | Long-lived workloads; persisted in storage; revocable by accessor |
| **Batch** | Short-lived, high-throughput; not persisted; cannot be renewed; lighter on Vault |
| **Root** | Never used in production; only for initial setup; revoke immediately |

```bash
# Create a batch token (lighter, used for high-volume scenarios)
vault token create -type=batch -ttl=5m -policy=read-only
```

---

## Auth Method Comparison

| Auth Method | Best For | Secret Delivered By |
|-------------|----------|---------------------|
| Kubernetes | Pods with SA tokens | Projected K8s volume |
| AppRole | CI jobs, legacy apps | Pipeline at deploy time |
| AWS IAM | EC2/ECS/Lambda | Instance metadata |
| JWT/OIDC | CI/CD OIDC tokens | OIDC provider |

For new Kubernetes workloads: always use the Kubernetes auth method. The SA token is already in every pod and Vault can verify it without any shared secret.

---

## Key Takeaways

- Auth methods map external identity to Vault policies; policies control path + capability access.
- Kubernetes auth uses the pod's projected SA JWT — no shared secret, no bootstrapping problem.
- AppRole needs a secret_id delivered securely; response wrapping prevents secret_id exposure in logs.
- JWT/OIDC auth unlocks Vault for CI/CD systems (GitHub Actions, GitLab) using their native OIDC tokens.
- Short token TTLs (1h) with renewals are preferred over long-lived tokens; Vault Agent manages the renewal loop.


## Debugging Vault Auth Methods

Auth method failures almost always come down to identity mismatches—the token Vault receives does not match what the configured role expects.

| Symptom | Likely cause | Fix |
|---------|--------------|-----|
| Kubernetes auth returns `entry for role not found` | Role not created for this service account / namespace combination | Create role: `vault write auth/kubernetes/role/<name> bound_service_account_names=<sa> bound_service_account_namespaces=<ns>` |
| `permission denied` after successful auth | Token issued but policy does not allow the path | Run `vault token capabilities <token> <path>` to verify |
| Kubernetes auth fails with `invalid JWT signature` | Vault's `kubernetes_host` or CA cert misconfigured | Verify `kubernetes_host` matches the apiserver address reachable from Vault |
| AppRole login returns `invalid secret_id` | Secret ID consumed (single-use) or expired | Generate a new secret ID; use response-wrapping for delivery |
| JWT/OIDC auth fails with `token is expired` | Clock skew between Vault and the OIDC provider | Ensure NTP sync on Vault nodes; allow `bound_claims` with leeway |
| Token TTL is 768h even though role sets `ttl=1h` | Token was created with a system default policy overriding TTL | Check `vault token lookup <token>` for effective TTL; fix default token TTL in system |
| Auth method not enabled at expected path | Mounted at different path (`auth/k8s` vs `auth/kubernetes`) | List mounts: `vault auth list`; use correct path in app config |
| `vault login -method=aws` fails in ECS | Instance profile not associated with the task role | Attach correct IAM role to ECS task definition |

### Diagnose each

```bash
# List all enabled auth methods and their paths
vault auth list -detailed

# Check Kubernetes auth configuration
vault read auth/kubernetes/config

# List roles configured for Kubernetes auth
vault list auth/kubernetes/role

# Inspect a specific role
vault read auth/kubernetes/role/my-app

# Test token capabilities on a path
vault token capabilities <token> secret/data/my-app/config

# Decode a Kubernetes SA token (to inspect claims)
kubectl get secret $(kubectl get sa my-sa -o jsonpath='{.secrets[0].name}')   -o jsonpath='{.data.token}' | base64 -d |   python3 -I -c "import sys,json,base64; parts=sys.stdin.read().split('.'); print(json.loads(base64.b64decode(parts[1]+'==')))"
```

## Checkpoint

You're ready for the next module when you can, without looking anything up:

1. What three fields define a Kubernetes auth role, and what happens if the pod's service account does not match any role?
2. Why is AppRole's `secret_id` conceptually similar to a password, and how does response wrapping mitigate the risk of it leaking in CI logs?
3. A pod gets a Vault token via Kubernetes auth but then receives 403 on reads. What is the diagnostic command and what does it tell you?
4. JWT/OIDC auth uses `bound_claims`. What is a `bound_claim` and give an example for a GitHub Actions workflow?
5. What is the token TTL hierarchy in Vault (role TTL, mount TTL, system default TTL) and which takes precedence?
6. Why does Vault's Kubernetes auth method not require a shared secret between the pod and Vault?
7. A pod's projected service account token has `audience: vault` set. What must Vault's Kubernetes auth configuration specify to accept it?
8. `vault token renew` fails with `token is not renewable`. What does this mean and how is it set?
9. Explain the difference between a periodic token and a renewable token in Vault.
10. What command lists the policies attached to the current token?

➡ Next: Module 3 — Secrets Engines (`03-secrets-engines.md`)