# Challenge 03: Dynamic Postgres Credentials — Solution

## Step 1: Exec into Vault Pod

```bash
VAULT_POD=$(kubectl get pod -n dojo-vault -l app=vault -o jsonpath='{.items[0].metadata.name}')
kubectl exec -n dojo-vault "$VAULT_POD" -- sh
export VAULT_ADDR=http://127.0.0.1:8200
export VAULT_TOKEN=root
```

## Step 2: Enable Database Secrets Engine

```bash
vault secrets enable database
# Success! Enabled the database secrets engine at: database/
```

## Step 3: Configure PostgreSQL Connection

```bash
vault write database/config/prod-postgres \
  plugin_name=postgresql-database-plugin \
  allowed_roles="app-read" \
  connection_url="postgresql://{{username}}:{{password}}@postgres.dojo-vault.svc:5432/appdb" \
  username="vaultroot" \
  password="VaultR00tPass123"
```

## Step 4: Rotate Root Credential

```bash
vault write -f database/config/prod-postgres/rotate-root
# Success! — Vault now owns the vaultroot password; the original is unusable
```

## Step 5: Create the app-read Role

```bash
vault write database/roles/app-read \
  db_name=prod-postgres \
  creation_statements="CREATE ROLE \"{{name}}\" WITH LOGIN PASSWORD '{{password}}' VALID UNTIL '{{expiration}}';" \
  revocation_statements="DROP ROLE IF EXISTS \"{{name}}\";" \
  default_ttl=1h \
  max_ttl=24h
```

## Step 6: Request a Credential

```bash
vault read database/creds/app-read
# Key                Value
# ---                -----
# lease_id           database/creds/app-read/abc123
# lease_duration     1h
# lease_renewable    true
# password           A1b2-randomPass
# username           v-root-app-read-xK9pQ2-1234567890
```

## Step 7: Verify It Works

Exit the vault pod and test from the postgres pod:

```bash
exit
PG_POD=$(kubectl get pod -n dojo-vault -l app=postgres -o jsonpath='{.items[0].metadata.name}')
# Replace with your generated username and password
kubectl exec -n dojo-vault "$PG_POD" -- \
  sh -c "PGPASSWORD='A1b2-randomPass' psql -U 'v-root-app-read-xK9pQ2-1234567890' -d appdb -h 127.0.0.1 -c 'SELECT 1;'"
# ?column?
# ----------
#         1
```

## Step 8: Get the Flag

```bash
kubectl exec -n dojo-vault "$VAULT_POD" -- \
  sh -c 'VAULT_ADDR=http://127.0.0.1:8200 VAULT_TOKEN=root vault kv get -field=flag secret/dojo/challenge-03'
# KUBE{dynamic_postgres_creds_via_database_engine}
```

**Flag: `KUBE{dynamic_postgres_creds_via_database_engine}`**

---

## Why rotate-root Matters

After `vault write database/config/prod-postgres username=vaultroot password=VaultR00tPass123`, the original password is stored in Vault's config (readable by anyone with `read` on `database/config/prod-postgres`). Calling `rotate-root` generates a new random password, updates it in Postgres, and stores only the new one. The original `VaultR00tPass123` is now invalid.
