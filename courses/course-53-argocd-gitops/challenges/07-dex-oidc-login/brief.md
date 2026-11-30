# Dex OIDC Discovery

The platform team configured ArgoCD with Dex for OIDC-based SSO. The Dex configuration lives inside the ArgoCD system ConfigMap — a single YAML object that controls everything from the Dex issuer URL to its OAuth client registrations.

A new team member asks: "Where is the OIDC client secret for the ArgoCD UI stored?" The answer reveals something interesting about how ArgoCD bootstraps its own authentication.

This is a discovery challenge. There is no code to write and no resource to create. Navigate the ArgoCD configuration, understand the Dex OIDC client registration structure, and find what's hidden there.

## Context

`setup.sh` configured the `argocd-cm` ConfigMap with:
- An ArgoCD URL
- A `dex.config` field containing a full Dex OIDC configuration
- A `staticClients` section with an OIDC client registration
- A static password for `dojo@example.com`

## Mission

Find the flag. It follows the `KUBE{...}` format and is embedded in the ArgoCD system configuration.

## Where to Look

ArgoCD's primary configuration lives in the `argocd-cm` ConfigMap. This ConfigMap has specific keys that control various ArgoCD features:

| Key | Purpose |
|-----|---------|
| `url` | External ArgoCD URL |
| `dex.config` | Full Dex OIDC configuration (multi-line YAML) |
| `oidc.config` | Direct OIDC (bypasses Dex) |
| `resource.customizations` | Custom health checks |
| `repositories` | Repository credentials |

The `dex.config` field is itself a YAML document embedded as a string. It follows the [Dex configuration format](https://dexidp.io/docs/configuration/).

## Useful Commands

```bash
# View the full ConfigMap
kubectl get cm argocd-cm -n dojo-argocd -o yaml

# Extract just the dex.config field (renders the embedded YAML)
kubectl get cm argocd-cm -n dojo-argocd \
  -o jsonpath='{.data.dex\.config}'

# List all keys in argocd-cm
kubectl get cm argocd-cm -n dojo-argocd \
  -o jsonpath='{range .data}{@}..{end}'
```

## Dex staticClients Structure

In Dex, `staticClients` is a list of pre-registered OAuth clients. Each client has:
- `id` — the client ID (sent as `client_id` in the OAuth flow)
- `secret` — the client secret (sent as `client_secret` in the OAuth flow)
- `redirectURIs` — allowed callback URLs

The ArgoCD UI registers itself as a Dex static client so it can receive OIDC tokens after user login. The client secret is shared between Dex and the ArgoCD API Server.

## Verify

```bash
bash courses/course-53-argocd-gitops/challenges/07-dex-oidc-login/verify.sh
```

The verify script will confirm you are looking in the right place and print the flag.
