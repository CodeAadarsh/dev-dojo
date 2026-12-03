# Module 7 — Secrets with ArgoCD

## The Core Rule

**Never store plaintext secrets in Git.** A GitOps repository is meant to be the source of truth for desired state, but secrets require confidentiality that plain Git does not provide — even in private repos. The common failure modes:

- Private repo becomes public accidentally
- Developer clones repo to laptop → secret leaks through laptop compromise
- Git history retains secrets even after deletion (requires `git filter-branch` or BFG to purge)
- Internal audit tools scan Git history for credential patterns

There are three mainstream approaches to secrets with ArgoCD, each with distinct security properties.

## Approach 1: Sealed Secrets

**What it is:** An in-cluster controller (from Bitnami Labs) that decrypts `SealedSecret` CRs into native Kubernetes Secrets. The encryption key lives only inside the cluster.

**How it works:**
1. Install the Sealed Secrets controller (runs in `kube-system` or `sealed-secrets` namespace)
2. The controller generates an asymmetric key pair on startup and stores it as a TLS Secret
3. Use `kubeseal` CLI to encrypt a Kubernetes Secret with the controller's public key → produces a `SealedSecret` YAML
4. Commit the `SealedSecret` YAML to Git (safe — only the cluster holding the private key can decrypt it)
5. ArgoCD syncs the `SealedSecret` to the cluster → the controller decrypts it into a native Secret

```bash
# Seal a secret
kubectl create secret generic app-creds \
  --from-literal=password=supersecret \
  --dry-run=client -o yaml \
  | kubeseal --controller-namespace sealed-secrets \
             --format yaml > sealed-app-creds.yaml

# The output is safe to commit:
cat sealed-app-creds.yaml
# apiVersion: bitnami.com/v1alpha1
# kind: SealedSecret
# metadata:
#   name: app-creds
#   namespace: default
# spec:
#   encryptedData:
#     password: AgBy3i4OJSWK...  ← RSA-OAEP encrypted ciphertext
```

**Key rotation:** The Sealed Secrets controller supports multiple active keys. When you rotate keys, old SealedSecrets (encrypted with the old key) remain decryptable as long as the old key is retained in the cluster. Re-sealing with the new key is a planned maintenance task.

**Scope annotations:** By default, a SealedSecret can only be decrypted in the namespace it was sealed for. The `sealedsecrets.bitnami.com/cluster-wide: "true"` annotation makes it cluster-wide (use sparingly).

**Limitations:**
- Secrets are only as safe as your Kubernetes RBAC. Anyone who can `kubectl get secret` in the namespace can read the decrypted value.
- The private key is in-cluster — if the cluster is compromised, all sealed secrets are compromised.
- Cross-cluster: each cluster has its own keys. You must re-seal for each cluster or use cluster-wide key sharing (not recommended).

## Approach 2: External Secrets Operator (ESO)

**What it is:** A controller that creates Kubernetes Secrets from values stored in external secret managers: AWS Secrets Manager, GCP Secret Manager, HashiCorp Vault, Azure Key Vault, 1Password, Doppler, etc.

**Architecture:**
```
Git repo → ExternalSecret CR (safe to commit, no secret values)
           ↓ (ArgoCD syncs)
Cluster → ESO controller reads ExternalSecret
           ↓ (fetches from external store)
External secret store (AWS SM, Vault, etc.)
           ↓ (injects value)
Kubernetes Secret (created/updated by ESO)
```

**ExternalSecret manifest (safe to commit):**
```yaml
apiVersion: external-secrets.io/v1beta1
kind: ExternalSecret
metadata:
  name: app-creds
  namespace: app
spec:
  refreshInterval: 1h          # re-fetch from the store every hour
  secretStoreRef:
    name: aws-secretsmanager   # a ClusterSecretStore or SecretStore resource
    kind: ClusterSecretStore
  target:
    name: app-creds            # the Kubernetes Secret to create
    creationPolicy: Owner      # ESO owns the Secret lifecycle
  data:
    - secretKey: password      # key in the Kubernetes Secret
      remoteRef:
        key: prod/app/creds    # path in AWS Secrets Manager
        property: password     # JSON key within the secret value
```

**SecretStore (safe to commit — has no credentials itself):**
```yaml
apiVersion: external-secrets.io/v1beta1
kind: ClusterSecretStore
metadata:
  name: aws-secretsmanager
spec:
  provider:
    aws:
      service: SecretsManager
      region: us-east-1
      auth:
        jwt:               # use IRSA (IAM Roles for Service Accounts)
          serviceAccountRef:
            name: external-secrets
            namespace: external-secrets
```

**ESO's main advantage over Sealed Secrets:** Rotating a secret in AWS Secrets Manager automatically propagates to the cluster within the `refreshInterval`. No re-sealing required. This is critical for high-rotation credentials (database passwords, API keys that rotate on a schedule).

**ESO's main challenge:** Requires a managed secret store. In a pure on-prem or airgapped environment, you need Vault or a similar self-hosted store.

## Approach 3: ArgoCD Vault Plugin (AVP)

**What it is:** A Config Management Plugin (CMP) that runs inside the ArgoCD Repo Server and replaces placeholder strings in manifests with values fetched from Vault (or other stores) at render time.

**How it works:**
1. Install AVP as a sidecar on the Repo Server Pod
2. Manifests in Git contain placeholder strings like `<path:secret/data/app#password>`
3. At sync time, AVP replaces the placeholders with the actual secret values before applying to the cluster
4. The cluster never sees the placeholder; the final manifest has the real secret

**Example manifest with AVP placeholders (safe to commit):**
```yaml
apiVersion: v1
kind: Secret
metadata:
  name: app-creds
  annotations:
    avp.kubernetes.io/path: "secret/data/app"  # Vault path
type: Opaque
stringData:
  password: <password>     # replaced by AVP at render time
  api-key: <api_key>
```

**Plugin configuration in ArgoCD Application:**
```yaml
spec:
  source:
    plugin:
      name: argocd-vault-plugin
      env:
        - name: VAULT_ADDR
          value: https://vault.company.com
        - name: AVP_AUTH_TYPE
          value: k8s           # use K8s service account auth
```

**AVP limitations:**
- If Vault is unreachable at sync time, the sync fails (secrets not available → app doesn't deploy)
- Secrets pass through the ArgoCD Repo Server process — a compromise of the Repo Server exposes secret values during sync
- Harder to test locally (manifests with placeholders don't apply directly with `kubectl`)

## Comparison

| Dimension | Sealed Secrets | ESO | AVP |
|-----------|---------------|-----|-----|
| Secret storage | Encrypted in Git | External store | External store |
| Rotation trigger | Manual re-seal + commit | Automatic (refreshInterval) | Manual sync or webhook |
| K8s Secret created | Yes (by controller) | Yes (by controller) | Yes (by ArgoCD Repo Server) |
| Airgap friendly | Yes (self-contained) | Requires external store | Requires Vault |
| Cross-cluster | Per-cluster keys | Same external store | Same Vault |
| Complexity | Low | Medium | High (CMP setup) |

**For a local kind cluster or early-stage platform:** Sealed Secrets. Simple, no external dependencies.

**For cloud-native platforms with AWS/GCP/Azure:** ESO with IRSA or Workload Identity. Secret rotation is automatic.

**For Vault-first security posture:** AVP or ESO with the Vault provider. AVP if you want secrets to never land in Kubernetes Secrets (direct-to-Pod injection); ESO if you want the Kubernetes Secret lifecycle.

## What to Never Do

- `kubectl create secret` without a corresponding SealedSecret or ExternalSecret in Git — the next reconcile won't create it on a new cluster
- Store credentials in ArgoCD Application `.spec.source.helm.parameters` or `values.yaml` with the secret values inlined — these are stored in the Application resource, which is readable by anyone with ArgoCD access
- Use `helm.valueFiles` pointing to a file that contains secrets — ArgoCD caches this in Redis in plaintext
- Hardcode secrets in ConfigMaps masquerading as non-sensitive — the distinction matters for RBAC and audit trails

## Secret Lifecycle in GitOps

```
1. Developer creates a secret value in Vault/AWS SM
2. Developer creates ExternalSecret CR YAML or runs kubeseal
3. ExternalSecret/SealedSecret committed to Git
4. ArgoCD syncs → cluster has the Secret CR
5. Pod mounts the Secret → application gets the credential
6. When rotating: update value in Vault/AWS SM → ESO auto-rotates
                  OR run kubeseal again → commit new SealedSecret → ArgoCD syncs
```

The GitOps loop for secrets is complete: every Secret in the cluster has a corresponding object in Git (ExternalSecret or SealedSecret) that describes how to obtain it. A fresh cluster rebuild re-creates all Secrets from Git + the external store.

## Debugging Secrets with ArgoCD

| Symptom | Likely cause | Fix |
|---------|-------------|-----|
| Sealed Secrets controller cannot decrypt a SealedSecret | SealedSecret was sealed with a key from a different cluster or the key was rotated and old key deleted | Re-seal with the current cluster's public key; ensure old keys are retained during rotation |
| `kubeseal` fails with "certificate is not yet valid" | Clock skew between workstation and the Sealed Secrets controller | Sync system clock; pass `--cert` explicitly using `kubeseal --fetch-cert` output |
| ExternalSecret shows `SecretSyncedError` | ESO cannot authenticate to the external store (wrong IRSA role, Vault token expired, wrong region) | Check ESO controller logs and the `ExternalSecret.status.conditions` field |
| Secret is not updating after rotation in AWS Secrets Manager | `refreshInterval` is too long (default `0` = never refresh) | Set a non-zero `refreshInterval` on the ExternalSecret (e.g., `1h`) |
| AVP sync fails with "could not find secret at path" | Vault path in the manifest placeholder doesn't match the actual Vault secret path | Check the placeholder syntax and that the Vault path exists and the service account has `read` capability |
| A fresh cluster doesn't have the Secrets after a rebuild | Secrets were created with `kubectl create secret` without a corresponding SealedSecret or ExternalSecret in Git | Migrate all Secrets to SealedSecret or ExternalSecret and commit to Git |
| Pod fails to start with "secret not found" after ArgoCD sync | ESO or Sealed Secrets controller synced the Application but the controller reconcile hasn't run yet | Wait for the controller to reconcile; add a PostSync hook that verifies the Secret exists |

### Diagnose each

```bash
# Check ESO sync status for a specific ExternalSecret
kubectl get externalsecret app-creds -n app \
  -o jsonpath='{.status.conditions}' | jq .

# Check ESO controller logs for auth errors
kubectl logs -n external-secrets deployment/external-secrets \
  | grep -E "error|Error|failed" | tail -20

# Verify Sealed Secrets controller has the decryption key
kubectl get secret -n sealed-secrets \
  -l sealedsecrets.bitnami.com/sealed-secrets-key

# Check AVP sidecar logs on the Repo Server
kubectl logs -n argocd deployment/argocd-repo-server -c argocd-vault-plugin \
  | grep -E "error|fetching|path" | tail -20
```

## Checkpoint

You're ready for the next module when you can, without looking anything up:

1. Explain why storing a plaintext Kubernetes Secret in a private Git repo is still a security risk.
2. Describe how Sealed Secrets encryption works end-to-end: from `kubeseal` on the developer's laptop to the decrypted Secret in the cluster.
3. Explain what happens to existing SealedSecrets when the Sealed Secrets controller rotates its key pair.
4. Describe how ESO's `refreshInterval` enables automatic secret rotation and contrast this with the Sealed Secrets approach.
5. Explain the security boundary difference between ESO and AVP: which component touches plaintext secret values and when.
6. Given that AVP runs inside the ArgoCD Repo Server, explain the blast-radius if the Repo Server Pod is compromised.
7. Explain why `kubectl create secret` without a corresponding object in Git breaks the GitOps loop and what specifically fails on a fresh cluster rebuild.
8. For each of the three approaches (Sealed Secrets, ESO, AVP), name the scenario where it is the best choice and explain why.

➡ Next: Module 8 — Fleet Management at Scale
