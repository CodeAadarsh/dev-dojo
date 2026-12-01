#!/usr/bin/env bash
set -euo pipefail

NAMESPACE="dojo-vault"
VAULT_ROOT_PASS="VaultR00tPass123"

echo "==> Setting up: Lease Revocation (challenge 07)"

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

VAULT_POD=$(kubectl get pod -n "$NAMESPACE" -l app=vault \
  -o jsonpath='{.items[0].metadata.name}')
PG_POD=$(kubectl get pod -n "$NAMESPACE" -l app=postgres \
  -o jsonpath='{.items[0].metadata.name}')

echo "[*] Granting CREATEROLE to vaultroot..."
kubectl exec -n "$NAMESPACE" "$PG_POD" -- \
  psql -U vaultroot -d appdb -c "ALTER ROLE vaultroot CREATEROLE;" 2>/dev/null || true

echo "[*] Configuring Vault database engine..."
kubectl exec -n "$NAMESPACE" "$VAULT_POD" -- sh -c "
export VAULT_ADDR=http://127.0.0.1:8200
export VAULT_TOKEN=root

vault secrets enable -path=secret kv-v2 2>/dev/null || true
vault secrets enable database 2>/dev/null || true

vault write database/config/prod-postgres \
  plugin_name=postgresql-database-plugin \
  allowed_roles='app-incident' \
  connection_url='postgresql://{{username}}:{{password}}@postgres.dojo-vault.svc:5432/appdb' \
  username=vaultroot \
  password=$VAULT_ROOT_PASS

vault write database/roles/app-incident \
  db_name=prod-postgres \
  creation_statements=\"CREATE ROLE \\\"{{name}}\\\" WITH LOGIN PASSWORD '{{password}}' VALID UNTIL '{{expiration}}';\" \
  revocation_statements=\"DROP ROLE IF EXISTS \\\"{{name}}\\\";\" \
  default_ttl=24h \
  max_ttl=72h

# Generate a live credential and store it in KV for the learner to revoke
CRED_JSON=\$(vault read -format=json database/creds/app-incident 2>/dev/null)
DYN_USER=\$(printf '%s' \"\$CRED_JSON\" | grep '\"username\"' | sed 's/.*: *\"//;s/\".*//')
DYN_PASS=\$(printf '%s' \"\$CRED_JSON\" | grep '\"password\"' | sed 's/.*: *\"//;s/\".*//')
LEASE_ID=\$(printf '%s' \"\$CRED_JSON\" | grep '\"lease_id\"' | sed 's/.*: *\"//;s/\".*//')

vault kv put secret/dojo/live-creds username=\"\$DYN_USER\" password=\"\$DYN_PASS\"
vault kv put secret/dojo/live-lease  lease_id=\"\$LEASE_ID\"
vault kv put secret/dojo/challenge-07 flag='KUBE{lease_revoked_creds_dead_at_database}'
"

echo ""
echo "==> Setup complete."
echo ""
echo "    Live credential stored at:  secret/dojo/live-creds  (username, password)"
echo "    Lease ID stored at:         secret/dojo/live-lease   (lease_id)"
echo ""
echo "    Your tasks:"
echo "    1. vault kv get secret/dojo/live-lease   # get the lease_id"
echo "    2. vault lease revoke <lease_id>          # revoke it"
echo "    3. Confirm psql fails: kubectl exec -n dojo-vault <pg-pod> -- \\"
echo "         sh -c \"PGPASSWORD=<pass> psql -U <user> -d appdb -h 127.0.0.1 -c 'SELECT 1;'\""
echo "    4. Run verify.sh"
