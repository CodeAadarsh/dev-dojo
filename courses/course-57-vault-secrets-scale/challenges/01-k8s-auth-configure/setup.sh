#!/usr/bin/env bash
set -euo pipefail

NAMESPACE="dojo-vault"

echo "==> Setting up: Kubernetes Auth Method (challenge 01)"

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
  name: dojo-reader
  namespace: dojo-vault
---
apiVersion: rbac.authorization.k8s.io/v1
kind: ClusterRoleBinding
metadata:
  name: vault-auth-delegator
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

echo ""
echo "==> Setup complete."
echo "    Vault is running in dev mode with root token 'root'."
echo ""
echo "    Your tasks:"
echo "    1. Enable kubernetes auth: vault auth enable kubernetes"
echo "    2. Configure it with the cluster API server and CA cert"
echo "    3. Create a policy granting read on secret/data/dojo/*"
echo "    4. Create a role 'dojo-reader' bound to SA 'dojo-reader' in namespace dojo-vault"
echo "    5. Write secret/dojo/challenge-01 with field: flag=KUBE{k8s_auth_jwt_bound_service_account}"
echo ""
echo "    Exec into vault: kubectl exec -n $NAMESPACE deploy/vault -- sh"
echo "    Inside: export VAULT_ADDR=http://127.0.0.1:8200; export VAULT_TOKEN=root"
