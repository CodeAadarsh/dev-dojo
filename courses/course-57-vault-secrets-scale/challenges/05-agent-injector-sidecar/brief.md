# Vault Agent Injector: Inject Secret into Pod

Your team wants zero application code changes for secret delivery. The Vault Agent Injector webhook mutates pods at admission time to inject a sidecar that writes secrets to `/vault/secrets/`.

Setup deploys:
- Vault 1.16.1 with the K8s auth method configured
- The Vault Agent Injector as a Deployment + MutatingWebhookConfiguration
- A KV v2 secret at `secret/app/config` with `api_key=supersecret42`

Your job is to deploy a pod annotated correctly so the injector delivers the secret to `/vault/secrets/app-config` inside the pod.

## Required Pod Annotations

```yaml
vault.hashicorp.com/agent-inject: "true"
vault.hashicorp.com/role: "app-injector"
vault.hashicorp.com/agent-inject-secret-app-config: "secret/data/app/config"
vault.hashicorp.com/agent-inject-template-app-config: |
  {{- with secret "secret/data/app/config" -}}
  api_key={{ .Data.data.api_key }}
  {{- end }}
```

The pod must use ServiceAccount `app-injector` in namespace `dojo-vault`.

## Verifier Checks

- Pod with label `app=injector-test` is Running
- `/vault/secrets/app-config` exists in the pod and contains `api_key=supersecret42`
- The flag is at `secret/dojo/challenge-05`

## Rules of Engagement

- Namespace: `dojo-vault`
- Vault root token: `root`
- Required SA: `app-injector`
- Required role: `app-injector`
- Secret path: `secret/data/app/config`
- Required pod label: `app=injector-test`
- Required file path in pod: `/vault/secrets/app-config`
