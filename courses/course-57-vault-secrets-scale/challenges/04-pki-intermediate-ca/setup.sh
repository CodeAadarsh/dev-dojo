#!/usr/bin/env bash
set -euo pipefail

NAMESPACE="dojo-vault"

echo "==> Setting up: PKI Intermediate CA (challenge 04)"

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
vault kv put secret/dojo/challenge-04 \
  flag="KUBE{pki_intermediate_ca_signed_by_root}"
'

echo ""
echo "==> Setup complete."
echo ""
echo "    Vault pod: $VAULT_POD"
echo "    Your tasks (exec into vault pod):"
echo "    1. vault secrets enable -path=pki pki"
echo "    2. vault secrets tune -max-lease-ttl=87600h pki"
echo "    3. vault write pki/root/generate/internal common_name='Dojo Root CA' ttl=87600h"
echo "    4. vault secrets enable -path=pki_int pki"
echo "    5. vault secrets tune -max-lease-ttl=43800h pki_int"
echo "    6. vault write -format=json pki_int/intermediate/generate/internal common_name='Dojo Intermediate CA' | <parse csr>"
echo "    7. Sign CSR with root: vault write -format=json pki/root/sign-intermediate csr=@int.csr format=pem_bundle ttl=43800h"
echo "    8. Import: vault write pki_int/intermediate/set-signed certificate=@signed-int.pem"
echo "    9. vault write pki_int/roles/dojo-services allowed_domains=dojo-vault.svc.cluster.local allow_subdomains=true max_ttl=72h"
