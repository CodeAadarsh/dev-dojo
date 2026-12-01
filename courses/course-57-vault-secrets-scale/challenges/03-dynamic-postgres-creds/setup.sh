#!/usr/bin/env bash
set -euo pipefail

NAMESPACE="dojo-vault"
VAULT_ROOT_PASS="VaultR00tPass123"

echo "==> Setting up: Dynamic Postgres Credentials (challenge 03)"

kubectl create namespace "$NAMESPACE" --dry-run=client -o yaml | kubectl apply -f -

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
---
apiVersion: v1
kind: Service
metadata:
  name: postgres
  namespace: dojo-vault
spec:
  selector:
    app: postgres
  ports:
    - port: 5432
      targetPort: 5432
---
apiVersion: apps/v1
kind: Deployment
metadata:
  name: postgres
  namespace: dojo-vault
spec:
  replicas: 1
  selector:
    matchLabels:
      app: postgres
  template:
    metadata:
      labels:
        app: postgres
    spec:
      containers:
        - name: postgres
          image: postgres:16-alpine
          ports:
            - containerPort: 5432
          env:
            - name: POSTGRES_DB
              value: appdb
            - name: POSTGRES_USER
              value: vaultroot
            - name: POSTGRES_PASSWORD
              value: VaultR00tPass123
          readinessProbe:
            exec:
              command:
                - pg_isready
                - -U
                - vaultroot
                - -d
                - appdb
            initialDelaySeconds: 5
            periodSeconds: 5
EOF

echo "[*] Waiting for Vault and Postgres..."
kubectl wait --for=condition=Ready pod -l app=vault -n "$NAMESPACE" --timeout=120s
kubectl wait --for=condition=Ready pod -l app=postgres -n "$NAMESPACE" --timeout=120s

echo "[*] Seeding KV flag and granting Postgres CREATEROLE to vaultroot..."

VAULT_POD=$(kubectl get pod -n "$NAMESPACE" -l app=vault \
  -o jsonpath='{.items[0].metadata.name}')
PG_POD=$(kubectl get pod -n "$NAMESPACE" -l app=postgres \
  -o jsonpath='{.items[0].metadata.name}')

kubectl exec -n "$NAMESPACE" "$PG_POD" -- \
  psql -U vaultroot -d appdb -c "ALTER ROLE vaultroot CREATEROLE;" 2>/dev/null || true

kubectl exec -n "$NAMESPACE" "$VAULT_POD" -- sh -c '
export VAULT_ADDR=http://127.0.0.1:8200
export VAULT_TOKEN=root
vault secrets enable -path=secret kv-v2 2>/dev/null || true
vault kv put secret/dojo/challenge-03 \
  flag="KUBE{dynamic_postgres_creds_via_database_engine}"
'

echo ""
echo "==> Setup complete."
echo ""
echo "    Postgres: postgres.dojo-vault.svc:5432"
echo "    Database: appdb"
echo "    Initial vault root user: vaultroot / $VAULT_ROOT_PASS"
echo ""
echo "    Your tasks (exec into vault pod):"
echo "    1. vault secrets enable database"
echo "    2. vault write database/config/prod-postgres \\"
echo "         plugin_name=postgresql-database-plugin \\"
echo "         allowed_roles='app-read' \\"
echo "         connection_url='postgresql://{{username}}:{{password}}@postgres.dojo-vault.svc:5432/appdb' \\"
echo "         username=vaultroot \\"
echo "         password=$VAULT_ROOT_PASS"
echo "    3. vault write -f database/config/prod-postgres/rotate-root"
echo "    4. vault write database/roles/app-read db_name=prod-postgres \\"
echo "         creation_statements=\"CREATE ROLE \\\"{{name}}\\\" WITH LOGIN PASSWORD '{{password}}' VALID UNTIL '{{expiration}}';\" \\"
echo "         revocation_statements=\"DROP ROLE IF EXISTS \\\"{{name}}\\\";\" \\"
echo "         default_ttl=1h max_ttl=24h"
echo "    5. vault read database/creds/app-read"
