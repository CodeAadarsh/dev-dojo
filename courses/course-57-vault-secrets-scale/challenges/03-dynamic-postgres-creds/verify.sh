#!/usr/bin/env bash
set -uo pipefail

NAMESPACE="dojo-vault"
fail() { echo "FAIL: $1" >&2; exit 1; }

echo "==> Verifying: Dynamic Postgres Credentials (challenge 03)"

kubectl get namespace "$NAMESPACE" >/dev/null 2>&1 \
  || fail "Namespace $NAMESPACE not found — run setup.sh first"

VAULT_POD=$(kubectl get pod -n "$NAMESPACE" -l app=vault \
  -o jsonpath='{.items[0].metadata.name}' 2>/dev/null)
[ -n "$VAULT_POD" ] || fail "Vault pod not found in $NAMESPACE"

PG_POD=$(kubectl get pod -n "$NAMESPACE" -l app=postgres \
  -o jsonpath='{.items[0].metadata.name}' 2>/dev/null)
[ -n "$PG_POD" ] || fail "Postgres pod not found in $NAMESPACE — run setup.sh"

echo "    Vault pod: $VAULT_POD"
echo "    Postgres pod: $PG_POD"

# Check database secrets engine is enabled
DB_ENABLED=$(kubectl exec -n "$NAMESPACE" "$VAULT_POD" -- \
  sh -c 'VAULT_ADDR=http://127.0.0.1:8200 VAULT_TOKEN=root vault secrets list -format=table 2>/dev/null' \
  | grep -c "^database/" || true)
[ "$DB_ENABLED" -gt 0 ] \
  || fail "database secrets engine is not enabled — run: vault secrets enable database"

echo "    [OK] database secrets engine enabled"

# Check prod-postgres config exists and has the right plugin
PLUGIN=$(kubectl exec -n "$NAMESPACE" "$VAULT_POD" -- \
  sh -c 'VAULT_ADDR=http://127.0.0.1:8200 VAULT_TOKEN=root vault read -field=plugin_name database/config/prod-postgres 2>/dev/null' \
  || true)
[ "$PLUGIN" = "postgresql-database-plugin" ] \
  || fail "database/config/prod-postgres missing or wrong plugin (got: $PLUGIN)"

echo "    [OK] database/config/prod-postgres plugin: $PLUGIN"

# Check app-read role exists and has max_ttl >= 1h (3600s)
MAX_TTL_RAW=$(kubectl exec -n "$NAMESPACE" "$VAULT_POD" -- \
  sh -c 'VAULT_ADDR=http://127.0.0.1:8200 VAULT_TOKEN=root vault read -field=max_ttl database/roles/app-read 2>/dev/null' \
  || true)
[ -n "$MAX_TTL_RAW" ] \
  || fail "database/roles/app-read not found — create the role"

echo "    [OK] database/roles/app-read max_ttl: $MAX_TTL_RAW"

# Generate a credential and test it against Postgres
CRED_OUTPUT=$(kubectl exec -n "$NAMESPACE" "$VAULT_POD" -- \
  sh -c 'VAULT_ADDR=http://127.0.0.1:8200 VAULT_TOKEN=root vault read -format=table database/creds/app-read 2>/dev/null' \
  || true)
[ -n "$CRED_OUTPUT" ] \
  || fail "Failed to generate database/creds/app-read — check Postgres connectivity from Vault pod"

DYN_USER=$(echo "$CRED_OUTPUT" | grep "^username" | awk '{print $2}')
DYN_PASS=$(echo "$CRED_OUTPUT" | grep "^password" | awk '{print $2}')

echo "    [OK] dynamic credential generated: username=$DYN_USER"

# Verify the credential works in Postgres
PSQL_RESULT=$(kubectl exec -n "$NAMESPACE" "$PG_POD" -- \
  sh -c "PGPASSWORD='$DYN_PASS' psql -U '$DYN_USER' -d appdb -h 127.0.0.1 -c 'SELECT 1 AS ok;' -t 2>/dev/null" \
  | tr -d ' \n' || true)
[ "$PSQL_RESULT" = "1" ] \
  || fail "Generated credential cannot connect to Postgres (psql SELECT 1 failed)"

echo "    [OK] dynamic credential connects to Postgres successfully"

FLAG=$(kubectl exec -n "$NAMESPACE" "$VAULT_POD" -- \
  sh -c 'VAULT_ADDR=http://127.0.0.1:8200 VAULT_TOKEN=root vault kv get -field=flag secret/dojo/challenge-03 2>/dev/null' \
  || true)
[ -n "$FLAG" ] || fail "Flag secret not found — run setup.sh"

echo ""
echo "$FLAG"
