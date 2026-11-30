# Challenge 05: Vault Agent Injector — Solution

## Step 1: Deploy the Vault Agent Injector

The injector is a MutatingAdmissionWebhook deployed as a Kubernetes Deployment. The easiest path is Helm:

```bash
helm repo add hashicorp https://helm.releases.hashicorp.com
helm repo update

helm install vault-injector hashicorp/vault \
  --namespace dojo-vault \
  --set server.enabled=false \
  --set injector.enabled=true \
  --set injector.image.tag=1.16.1 \
  --set injector.externalVaultAddr=http://vault.dojo-vault.svc:8200
```

Verify the webhook is registered:

```bash
kubectl get mutatingwebhookconfiguration
# vault-agent-injector-cfg   ...
```

## Step 2: Deploy the Annotated Pod

```yaml
apiVersion: v1
kind: Pod
metadata:
  name: injector-test
  namespace: dojo-vault
  labels:
    app: injector-test
  annotations:
    vault.hashicorp.com/agent-inject: "true"
    vault.hashicorp.com/role: "app-injector"
    vault.hashicorp.com/agent-inject-secret-app-config: "secret/data/app/config"
    vault.hashicorp.com/agent-inject-template-app-config: |
      {{- with secret "secret/data/app/config" -}}
      api_key={{ .Data.data.api_key }}
      {{- end }}
spec:
  serviceAccountName: app-injector
  containers:
    - name: app
      image: busybox:1.36
      command: ["sh", "-c", "while true; do sleep 60; done"]
```

```bash
kubectl apply -f pod.yaml
```

## Step 3: Verify Injection

```bash
kubectl get pod injector-test -n dojo-vault
# Should show 2/2 Running (app + vault-agent sidecar)

kubectl exec -n dojo-vault injector-test -c app -- cat /vault/secrets/app-config
# api_key=supersecret42
```

## Step 4: Debug if Needed

```bash
# Check vault-agent-init logs
kubectl logs injector-test -n dojo-vault -c vault-agent-init

# Check vault-agent sidecar logs
kubectl logs injector-test -n dojo-vault -c vault-agent

# Common issues:
# - "entry for role app-injector not found": SA name or namespace mismatch
# - "permission denied": policy doesn't cover secret/data/app/*
# - "no such file or directory": template syntax error (note .Data.data for KV v2)
```

## Step 5: Get the Flag

```bash
VAULT_POD=$(kubectl get pod -n dojo-vault -l app=vault -o jsonpath='{.items[0].metadata.name}')
kubectl exec -n dojo-vault "$VAULT_POD" -- \
  sh -c 'VAULT_ADDR=http://127.0.0.1:8200 VAULT_TOKEN=root vault kv get -field=flag secret/dojo/challenge-05'
# KUBE{vault_agent_injector_sidecar_template}
```

**Flag: `KUBE{vault_agent_injector_sidecar_template}`**

---

## KV v2 Template Gotcha

In KV v2, the secret data is wrapped:
- KV v1: `.Data.api_key`
- KV v2: `.Data.data.api_key`

The path in the annotation is `secret/data/app/config` (the `data/` prefix is required for KV v2). The template must use `.Data.data.<key>`.
