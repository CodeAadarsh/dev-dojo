#!/usr/bin/env bash
set -euo pipefail

NAMESPACE="dojo-vault"

echo "==> Setting up: KV v2 Versioning (challenge 02)"

kubectl create namespace "$NAMESPACE" --dry-run=client -o yaml | kubectl apply -f -

# Deploy Vault if not already running
if ! kubectl get deployment vault -n "$NAMESPACE" >/dev/null 2>&1; then
  kubectl apply -f - <<'EOF'
apiVersion: v1
kind: ServiceAccount
metadata:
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
fi

VAULT_POD=$(kubectl get pod -n "$NAMESPACE" -l app=vault \
  -o jsonpath='{.items[0].metadata.name}')

echo "[*] Seeding KV v2 engine and flag secret..."
kubectl exec -n "$NAMESPACE" "$VAULT_POD" -- sh -c '
export VAULT_ADDR=http://127.0.0.1:8200
export VAULT_TOKEN=root

vault secrets enable -path=secret kv-v2 2>/dev/null || true

vault kv put secret/dojo/challenge-02 \
  flag="KUBE{kv2_rollback_soft_delete_version_control}"
'

echo ""
echo "==> Setup complete."
echo ""
echo "    Your tasks:"
echo "    1. Write 3 versions of secret/app/api-config:"
echo "       v1: api_key=v1-stable"
echo "       v2: api_key=v2-broken"
echo "       v3: api_key=v3-candidate"
echo "    2. Rollback: re-write with api_key=v1-stable (creates v4)"
echo "    3. Soft-delete version 2: vault kv delete -versions=2 secret/app/api-config"
echo ""
echo "    Read flag: exec into vault pod and run:"
echo "    vault kv get -field=flag secret/dojo/challenge-02"
