# Kubernetes Integration: Vault Agent Injector, VSO, and ESO

> **Module 06 · Course 57** — There are three mainstream ways to get Vault secrets into a Kubernetes pod: the Vault Agent Injector (sidecar), the Vault Secrets Operator (VSO), and the External Secrets Operator (ESO). They solve the same problem with different trade-offs. This module explains the architecture of each, when to choose which, and the operational gotchas that catch teams off guard.

---

## The Core Problem

Kubernetes Secrets are base64-encoded, stored unencrypted in etcd by default, and readable by anyone with `get secret` RBAC. Applications need a way to get secrets from Vault without:

1. Calling Vault's API themselves (couples every app to Vault's SDK)
2. Storing the Vault token in a Kubernetes Secret (circular — still exposed in etcd)
3. Requiring manual secret management

All three operators solve this by using the pod's ServiceAccount token to authenticate to Vault, then delivering the secret to the pod through some mechanism.

---

## Pattern 1: Vault Agent Injector (Sidecar/Init)

The Vault Agent Injector is a MutatingAdmissionWebhook. When a pod with Vault annotations is created, the webhook mutates the pod spec to add:
- An init container that pre-populates secret files before the application starts.
- Optionally, a sidecar container that keeps secrets fresh and renews the Vault token.

```
                     MutatingAdmissionWebhook
kubectl apply pod ──▶  vault-agent-injector  ──▶  mutated pod spec
                                                     ├── initContainer: vault-agent-init
                                                     ├── container: vault-agent (sidecar, optional)
                                                     └── container: my-app
                                                           └── volumeMount: /vault/secrets/
```

### Required Annotations

```yaml
apiVersion: v1
kind: Pod
metadata:
  annotations:
    vault.hashicorp.com/agent-inject: "true"
    vault.hashicorp.com/role: "my-app"
    # Inject a file at /vault/secrets/db-creds
    vault.hashicorp.com/agent-inject-secret-db-creds: "database/creds/app-read"
    # Custom template for the file (Go template)
    vault.hashicorp.com/agent-inject-template-db-creds: |
      {{- with secret "database/creds/app-read" -}}
      export DB_USER="{{ .Data.username }}"
      export DB_PASS="{{ .Data.password }}"
      {{- end }}
spec:
  serviceAccountName: my-app
```

The init container writes `/vault/secrets/db-creds` before the app container starts. The app can source it:

```bash
# In entrypoint or Dockerfile CMD:
source /vault/secrets/db-creds
exec node server.js
```

### Sidecar vs Init-Only

```yaml
# Init-only (agent exits after first write, no live renewal)
vault.hashicorp.com/agent-pre-populate-only: "true"

# Sidecar (stays alive, renews token, re-renders templates on rotation)
# Default when agent-inject: "true" and no pre-populate-only annotation
```

The sidecar pattern is preferred for dynamic secrets (database credentials) because the sidecar renews leases and re-renders the secret file when a new credential is generated. The init-only pattern is fine for KV secrets that don't change often.

### Response Wrapping

The injector supports response wrapping so the secret file contains a wrapping token, not the plaintext:

```yaml
vault.hashicorp.com/agent-inject-secret-db-creds: "database/creds/app-read"
vault.hashicorp.com/secret-volume-path-db-creds: "/vault/secrets"
vault.hashicorp.com/agent-inject-wrapping-token: "true"
```

The app unwraps the token using `vault unwrap` — an extra step but useful when the app wants to control the unwrap timing.

---

## Pattern 2: Vault Secrets Operator (VSO)

VSO is a Kubernetes operator (CRD + controller) that watches `VaultStaticSecret`, `VaultDynamicSecret`, and `VaultPKISecret` custom resources and syncs secrets from Vault into Kubernetes Secrets.

```
VaultDynamicSecret CR ──▶  VSO controller  ──▶  K8s Secret (synced)
                                                     ↑
                                              Pod reads secret normally
                                              (env var or volume mount)
```

### VaultAuth CR (Authentication)

```yaml
apiVersion: secrets.hashicorp.com/v1beta1
kind: VaultAuth
metadata:
  name: my-vault-auth
  namespace: production
spec:
  method: kubernetes
  mount: kubernetes
  kubernetes:
    role: my-app
    serviceAccount: my-app
    audiences:
      - vault
```

### VaultStaticSecret CR

```yaml
apiVersion: secrets.hashicorp.com/v1beta1
kind: VaultStaticSecret
metadata:
  name: app-config
  namespace: production
spec:
  vaultAuthRef: my-vault-auth
  mount: secret
  type: kv-v2
  path: app/config
  refreshAfter: 15m
  destination:
    name: app-config     # name of the resulting K8s Secret
    create: true
```

### VaultDynamicSecret CR

```yaml
apiVersion: secrets.hashicorp.com/v1beta1
kind: VaultDynamicSecret
metadata:
  name: db-creds
  namespace: production
spec:
  vaultAuthRef: my-vault-auth
  mount: database
  path: creds/app-read
  destination:
    name: db-creds        # K8s Secret
    create: true
  rolloutRestartTargets:
    - kind: Deployment
      name: api-server    # Triggers rolling restart when secret rotates
```

The `rolloutRestartTargets` field is critical for dynamic secrets — when the lease expires and VSO generates a new credential, it updates the K8s Secret and triggers a rolling restart of the target Deployment so pods pick up the new credential.

---

## Pattern 3: External Secrets Operator (ESO)

ESO is a broader operator that integrates with many secret stores (Vault, AWS Secrets Manager, GCP Secret Manager, Azure Key Vault, 1Password). It syncs external secrets into Kubernetes Secrets.

```yaml
# SecretStore: tells ESO where to find secrets
apiVersion: external-secrets.io/v1beta1
kind: SecretStore
metadata:
  name: vault-backend
  namespace: production
spec:
  provider:
    vault:
      server: "http://vault.dojo-vault.svc:8200"
      path: "secret"
      version: "v2"
      auth:
        kubernetes:
          mountPath: "kubernetes"
          role: "my-app"
          serviceAccountRef:
            name: my-app

---
# ExternalSecret: maps Vault paths to K8s Secret keys
apiVersion: external-secrets.io/v1beta1
kind: ExternalSecret
metadata:
  name: app-config
  namespace: production
spec:
  refreshInterval: 15m
  secretStoreRef:
    name: vault-backend
    kind: SecretStore
  target:
    name: app-config     # resulting K8s Secret
    creationPolicy: Owner
  data:
    - secretKey: db_password
      remoteRef:
        key: app/config
        property: db_password
```

---

## VSO vs ESO: When to Choose

| Concern | VSO | ESO |
|---------|-----|-----|
| Vault-only shop | Good fit | Overkill |
| Multi-cloud secret stores | Poor fit | Good fit |
| VaultDynamicSecret support | Yes (native) | No (KV only via ESO) |
| GitOps-friendly (ArgoCD) | Yes | Yes |
| Community size | Smaller | Larger |
| CRD proliferation | Low (3 CRDs) | High (10+ CRDs) |
| Rollout restart on rotation | Built-in | Requires annotation |

**Decision rule:** If your team uses only Vault and needs dynamic database or PKI secrets, use VSO. If you're multi-cloud or need a single operator across AWS Secrets Manager + Vault + 1Password, use ESO.

---

## Vault Agent Injector vs VSO vs ESO

| | Injector | VSO | ESO |
|-|----------|-----|-----|
| Secret delivery | File in pod | K8s Secret | K8s Secret |
| Dynamic DB creds | Yes (sidecar renews) | Yes (VSO renews + restart) | No |
| App code changes needed | No | No | No |
| K8s Secret created | No | Yes | Yes |
| Secret in etcd | No | Yes (use envelope encryption!) | Yes |
| Webhook dependency | Yes | No | No |
| Pod restart on rotation | No (file updated live) | Yes (rollout restart) | Depends |

The injector avoids creating K8s Secrets entirely — the secret lives only in the pod's tmpfs volume. VSO and ESO create K8s Secrets, which means etcd encryption must be enabled for parity security.

---

## Enabling etcd Encryption for K8s Secrets

If you use VSO or ESO, enable at-rest encryption for Kubernetes Secrets:

```yaml
# /etc/kubernetes/encryption-config.yaml
apiVersion: apiserver.config.k8s.io/v1
kind: EncryptionConfiguration
resources:
  - resources:
      - secrets
    providers:
      - aescbc:
          keys:
            - name: key1
              secret: <base64-encoded-32-byte-key>
      - identity: {}  # fallback for un-encrypted secrets
```

Pass `--encryption-provider-config` to the kube-apiserver. Existing secrets must be re-encrypted: `kubectl get secrets --all-namespaces -o json | kubectl replace -f -`.

---

## Key Takeaways

- The Vault Agent Injector delivers secrets as files in a pod tmpfs volume — never touches etcd.
- VSO and ESO deliver secrets as Kubernetes Secrets — enable etcd encryption if using either.
- For dynamic database credentials, VSO's `VaultDynamicSecret` with `rolloutRestartTargets` is the cleanest K8s-native pattern.
- ESO is the choice when you need a single operator across multiple secret backends.
- The injector's sidecar pattern is best for dynamic secrets (live renewal); init-only is fine for static KV secrets.


## Debugging Vault Kubernetes Integration

Kubernetes integration failures split across three layers: Vault auth (identity verification), secret delivery (injector, VSO, or ESO), and application consumption (file mount or K8s Secret).

| Symptom | Likely cause | Fix |
|---------|--------------|-----|
| VSO `VaultStaticSecret` stays in `NotReady` | Vault policy missing read on KV path | Add `capabilities = ["read"]` to policy for `secret/data/<path>` |
| ESO `ExternalSecret` stuck in `SecretSyncedError` | `ClusterSecretStore` or `SecretStore` auth credentials invalid | Check ESO operator logs: `kubectl logs -n external-secrets deploy/external-secrets` |
| Injector annotation present but init container not added | Vault Agent Injector webhook not installed or namespace not labelled | Verify `MutatingWebhookConfiguration`; label namespace: `vault.hashicorp.com/agent-inject=true` |
| Pod starts but `/vault/secrets/` directory is empty | Init container failed silently; policy denies secret path | Check vault-agent-init container logs; run `vault token capabilities` on the agent token |
| VSO `VaultDynamicSecret` not rolling out pods on rotation | `rolloutRestartTargets` not configured | Add target deployment to `spec.rolloutRestartTargets` |
| ESO syncing too slowly | Default `refreshInterval` is 1h | Set `spec.refreshInterval: 5m` on the `ExternalSecret` |
| etcd stores Kubernetes Secret in plaintext | Encryption at rest not configured for the kube-apiserver | Configure `EncryptionConfiguration` with `aescbc` provider; run re-encryption pass |
| Vault token for injector has wrong service account | Pod SA does not match the Kubernetes auth role's `bound_service_account_names` | Update Vault role or change pod SA annotation |

### Diagnose each

```bash
# Check VSO operator logs
kubectl logs -n vault-secrets-operator-system   deploy/vault-secrets-operator-controller-manager | tail -50

# Inspect VaultStaticSecret status
kubectl describe vaultstaticsecret my-secret -n my-namespace | grep -A10 "Status:"

# Verify ESO SecretStore is valid
kubectl get secretstore -n my-namespace
kubectl describe secretstore vault-backend -n my-namespace | grep -A5 "Conditions:"

# Check if MutatingWebhookConfiguration exists
kubectl get mutatingwebhookconfiguration | grep vault

# Verify injector annotation triggers mutation
kubectl get pod my-pod -o yaml | grep -A5 "vault.hashicorp.com"

# Test etcd encryption is active (should return unreadable bytes)
kubectl -n kube-system exec etcd-controlplane --   etcdctl get /registry/secrets/default/my-secret --prefix | hexdump -C | head
```

## Checkpoint

You're ready for the next module when you can, without looking anything up:

1. What is the fundamental delivery difference between the Vault Agent Injector and VSO/ESO? Which goes through etcd?
2. A `VaultStaticSecret` is in `Ready: false`. List the three most likely causes in priority order.
3. Why does using ESO with Kubernetes Secrets require enabling etcd encryption at rest, and what is the risk without it?
4. Describe what `rolloutRestartTargets` does in a VSO `VaultDynamicSecret` manifest.
5. The Vault Agent Injector adds an init container. Under what condition should you switch from init-only to sidecar mode?
6. What is the minimum Vault policy required for ESO to sync a KV v2 secret at path `secret/data/my-app/db`?
7. A `ClusterSecretStore` is in `Valid: false` after installation. What is the first kubectl command you run?
8. How does the Kubernetes auth method's JWT verification work at the network level? Does Vault call the kube-apiserver?
9. `external-secrets.io/v1beta1 ExternalSecret` has `creationPolicy: Owner`. What does this mean for the lifecycle of the generated Kubernetes Secret?

➡ Next: Module 7 — Vault Agent Injector (`07-vault-agent-injector.md`)