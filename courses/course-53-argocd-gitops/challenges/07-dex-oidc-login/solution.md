# Solution — Dex OIDC Discovery

## Finding the Flag

```bash
# Step 1: Extract the dex.config field
kubectl get cm argocd-cm -n dojo-argocd \
  -o jsonpath='{.data.dex\.config}'

# Step 2: Narrow to the secret field
kubectl get cm argocd-cm -n dojo-argocd \
  -o jsonpath='{.data.dex\.config}' | grep 'secret:'

# Output:
#   secret: KUBE{dex_oidc_federates_argocd_identity}
```

## What You Should Have Learned

The `dex.config` field in `argocd-cm` is a full Dex configuration document. It includes:

1. **issuer** — the OIDC issuer URL that Dex advertises (clients use this to discover endpoints)
2. **storage** — how Dex persists OAuth sessions (Kubernetes secrets is the standard for ArgoCD)
3. **staticClients** — pre-registered OAuth clients (ArgoCD UI is one of these)
4. **connectors** — upstream identity providers (GitHub, LDAP, SAML, mock)
5. **staticPasswords** — local user accounts (bcrypt-hashed passwords)

The `staticClients.secret` for the ArgoCD client is shared between Dex (which issues tokens) and the ArgoCD API Server (which validates them). In production, this should be a random string stored in `argocd-secret` (not plaintext in the ConfigMap) using the `$oidc.dex.clientSecret` reference:

```yaml
dex.config: |
  staticClients:
    - id: argocd
      secret: $oidc.dex.clientSecret   # references argocd-secret .data.oidc.dex.clientSecret
```

The challenge is intentionally storing the value inline to make it discoverable — a practice you should never use in production.

## Why This Matters

Understanding that ArgoCD stores its full OIDC configuration in a ConfigMap means:
1. You can audit the Dex config without SSH access to any server
2. Changes to SSO config are `kubectl apply` operations (GitOps-able)
3. The same ConfigMap governs what upstream identity providers are connected and what claims they emit

The `argocd-secret` Secret (not ConfigMap) stores the sensitive counterpart: OIDC client secrets, server TLS key, bcrypt admin password. The ConfigMap/Secret split is intentional: ConfigMaps for config, Secrets for credentials.
