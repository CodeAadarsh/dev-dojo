# Kubernetes Auth Method: First Configuration

Your team is on-boarding a new microservice to Vault. The service runs in Kubernetes and needs to authenticate to Vault using its pod's ServiceAccount token — no shared secrets, no manual token distribution. That is what the Kubernetes auth method is for.

A Vault 1.16.1 instance is deployed for you in `dojo-vault` in dev mode. Your job is to wire up the Kubernetes auth method so that a pod using the `dojo-reader` ServiceAccount in the `dojo-vault` namespace can log in and read a KV secret.

## Background

The Kubernetes auth method works as follows:

```
Pod presents its SA JWT token to Vault's /auth/kubernetes/login endpoint.
Vault calls the K8s TokenReview API to verify the JWT is valid.
Vault checks the token's subject (namespace/SA) against configured roles.
If the SA matches a role, Vault issues a token with the role's policies.
```

You need to:
1. Enable the `kubernetes` auth method
2. Configure it with the cluster's API server URL and CA cert
3. Create a policy that grants read on `secret/data/dojo/*`
4. Create a role `dojo-reader` bound to SA `dojo-reader` in namespace `dojo-vault`
5. Seed a KV secret at `secret/dojo/challenge-01` with `flag=KUBE{...}`
6. Verify the config from inside the Vault pod

## Setup

Vault is running in `dojo-vault` namespace. The root token is `root`.

```bash
export VAULT_ADDR=http://vault.dojo-vault.svc:8200
export VAULT_TOKEN=root
# or exec into the vault pod and run commands there
```

## Mission

Configure the Kubernetes auth method so that the verifier can confirm:
- `auth/kubernetes/config` is set (kubernetes_host is not empty)
- `auth/kubernetes/role/dojo-reader` exists and is bound to `dojo-reader` SA
- The KV secret at `secret/dojo/challenge-01` contains the flag field

## Rules of Engagement

- Namespace: `dojo-vault`
- Vault root token: `root`
- Vault pod label: `app=vault`
- Required role name: `dojo-reader`
- Required SA name: `dojo-reader`
- KV path: `secret/dojo/challenge-01`, field: `flag`
- Flag: retrieve it from `secret/dojo/challenge-01` once you seed it
