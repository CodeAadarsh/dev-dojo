#!/usr/bin/env bash
set -euo pipefail

NAMESPACE="dojo-vault"

echo "==> Setting up: Vault Agent Injector (challenge 05)"

kubectl create namespace "$NAMESPACE" --dry-run=client -o yaml | kubectl apply -f -

kubectl apply -f - <<'EOF'
apiVersion: v1
kind: ServiceAccount
metadata:
  name: vault
  namespace: dojo-vault
---
apiVersion: v1
kind: ServiceAccount
metadata:
  name: app-injector
  namespace: dojo-vault
---
apiVersion: rbac.authorization.k8s.io/v1
kind: ClusterRoleBinding
metadata:
  name: vault-auth-delegator-05
roleRef:
  apiGroup: rbac.authorization.k8s.io
  kind: ClusterRole
  name: system:auth-delegator
subjects:
  - kind: ServiceAccount
    name: vault
    namespace: dojo-vault
---
apiVersion: v1
kind: Service
metadata:
  name: vault
  namespace: dojo-vault
spec:
  selector:
    app: vault
  ports:
    - name: api
      port: 8200
      targetPort: 8200
---
apiVersion: apps/v1
kind: Deployment
metadata:
  name: vault
  namespace: dojo-vault
spec:
  replicas: 1
  selector:
    matchLabels:
      app: vault
  template:
    metadata:
      labels:
        app: vault
    spec:
      serviceAccountName: vault
      containers:
        - name: vault
          image: hashicorp/vault:1.16.1
          command:
            - vault
            - server
            - -dev
            - -dev-root-token-id=root
            - -dev-listen-address=0.0.0.0:8200
          ports:
            - containerPort: 8200
          env:
            - name: VAULT_DEV_ROOT_TOKEN_ID
              value: "root"
            - name: VAULT_ADDR
              value: "http://127.0.0.1:8200"
            - name: SKIP_SETCAP
              value: "true"
          readinessProbe:
            httpGet:
              path: /v1/sys/health
              port: 8200
            initialDelaySeconds: 5
            periodSeconds: 5
EOF

echo "[*] Waiting for Vault pod..."
kubectl wait --for=condition=Ready pod -l app=vault -n "$NAMESPACE" --timeout=120s

VAULT_POD=$(kubectl get pod -n "$NAMESPACE" -l app=vault \
  -o jsonpath='{.items[0].metadata.name}')

echo "[*] Configuring Vault: KV, auth, policy, role..."
kubectl exec -n "$NAMESPACE" "$VAULT_POD" -- sh -c '
export VAULT_ADDR=http://127.0.0.1:8200
export VAULT_TOKEN=root

vault secrets enable -path=secret kv-v2 2>/dev/null || true

vault kv put secret/app/config api_key=supersecret42

vault kv put secret/dojo/challenge-05 \
  flag="KUBE{vault_agent_injector_sidecar_template}"

vault auth enable kubernetes 2>/dev/null || true
vault write auth/kubernetes/config \
  kubernetes_host="https://kubernetes.default.svc.cluster.local:443" \
  kubernetes_ca_cert=@/var/run/secrets/kubernetes.io/serviceaccount/ca.crt \
  token_reviewer_jwt="$(cat /var/run/secrets/kubernetes.io/serviceaccount/token)"

vault policy write app-injector - <<POLICY
path "secret/data/app/*" {
  capabilities = ["read"]
}
POLICY

vault write auth/kubernetes/role/app-injector \
  bound_service_account_names=app-injector \
  bound_service_account_namespaces=dojo-vault \
  policies=app-injector \
  ttl=1h
'

echo ""
echo "==> Setup complete."
echo ""
echo "    Vault is configured. The Agent Injector is NOT deployed automatically —"
echo "    you need to deploy it and annotate your pod."
echo ""
echo "    Deploy the injector via Helm (from outside the cluster context):"
echo "    helm repo add hashicorp https://helm.releases.hashicorp.com"
echo "    helm install vault hashicorp/vault --namespace dojo-vault \\"
echo "      --set server.enabled=false \\"
echo "      --set injector.enabled=true \\"
echo "      --set injector.externalVaultAddr=http://vault.dojo-vault.svc:8200"
echo ""
echo "    Or apply the injector Deployment + webhook manually."
echo ""
echo "    Then deploy your annotated pod with:"
echo "    - serviceAccountName: app-injector"
echo "    - annotations: vault.hashicorp.com/agent-inject: 'true'"
echo "    - annotations: vault.hashicorp.com/role: 'app-injector'"
echo "    - annotations: vault.hashicorp.com/agent-inject-secret-app-config: 'secret/data/app/config'"
echo "    - label: app=injector-test"
