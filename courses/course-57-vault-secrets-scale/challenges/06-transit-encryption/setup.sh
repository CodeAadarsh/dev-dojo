#!/usr/bin/env bash
set -euo pipefail

NAMESPACE="dojo-vault"

echo "==> Setting up: Transit Encryption (challenge 06)"

kubectl create namespace "$NAMESPACE" --dry-run=client -o yaml | kubectl apply -f -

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
  kubectl wait --for=condition=Ready pod -l app=vault -n "$NAMESPACE" --timeout=120s
fi

VAULT_POD=$(kubectl get pod -n "$NAMESPACE" -l app=vault \
  -o jsonpath='{.items[0].metadata.name}')

kubectl exec -n "$NAMESPACE" "$VAULT_POD" -- sh -c '
export VAULT_ADDR=http://127.0.0.1:8200
export VAULT_TOKEN=root
vault secrets enable -path=secret kv-v2 2>/dev/null || true
vault kv put secret/dojo/challenge-06 \
  flag="KUBE{transit_encrypt_decrypt_roundtrip}"
'

echo ""
echo "==> Setup complete."
echo ""
echo "    Your tasks (exec into vault pod):"
echo "    1. vault secrets enable transit"
echo "    2. vault write -f transit/keys/customer-data"
echo "    3. PLAINTEXT=\$(printf '%s' 'vault-dojo-secret-payload' | base64)"
echo "       CIPHER=\$(vault write -field=ciphertext transit/encrypt/customer-data plaintext=\$PLAINTEXT)"
echo "    4. vault write -field=plaintext transit/decrypt/customer-data ciphertext=\$CIPHER | base64 -d"
echo "    5. vault write -f transit/keys/customer-data/rotate"
echo "    6. vault write transit/rewrap/customer-data ciphertext=\$CIPHER"
echo "       # Result should start with vault:v2:"
