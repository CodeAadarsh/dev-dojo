# Challenge 07: Lease Revocation — Solution

## Step 1: Read the Live Credential and Lease ID

```bash
VAULT_POD=$(kubectl get pod -n dojo-vault -l app=vault -o jsonpath='{.items[0].metadata.name}')
kubectl exec -n dojo-vault "$VAULT_POD" -- sh
export VAULT_ADDR=http://127.0.0.1:8200
export VAULT_TOKEN=root

vault kv get secret/dojo/live-creds
# username: v-root-app-incident-xK9pQ2-1234567890
# password: A1b2-randomPass

vault kv get secret/dojo/live-lease
# lease_id: database/creds/app-incident/abc123XYZ
```

## Step 2: Confirm It Works (Before Revocation)

From inside the postgres pod:

```bash
exit  # exit vault pod
PG_POD=$(kubectl get pod -n dojo-vault -l app=postgres -o jsonpath='{.items[0].metadata.name}')
kubectl exec -n dojo-vault "$PG_POD" -- \
  sh -c "PGPASSWORD='A1b2-randomPass' psql -U 'v-root-app-incident-xK9pQ2-1234567890' -d appdb -h 127.0.0.1 -c 'SELECT 1;'"
#  ?column?
# ----------
#         1
# (1 row)
```

## Step 3: Revoke the Lease

```bash
kubectl exec -n dojo-vault "$VAULT_POD" -- \
  sh -c 'VAULT_ADDR=http://127.0.0.1:8200 VAULT_TOKEN=root vault lease revoke database/creds/app-incident/abc123XYZ'
# Success! Revoked lease: database/creds/app-incident/abc123XYZ
```

Or revoke all leases for the role (incident response — you don't need the specific lease_id):

```bash
kubectl exec -n dojo-vault "$VAULT_POD" -- \
  sh -c 'VAULT_ADDR=http://127.0.0.1:8200 VAULT_TOKEN=root vault lease revoke -prefix database/creds/app-incident'
# All leases revoked under prefix database/creds/app-incident
```

## Step 4: Confirm the Credential is Dead

```bash
kubectl exec -n dojo-vault "$PG_POD" -- \
  sh -c "PGPASSWORD='A1b2-randomPass' psql -U 'v-root-app-incident-xK9pQ2-1234567890' -d appdb -h 127.0.0.1 -c 'SELECT 1;'"
# psql: error: connection to server at "127.0.0.1", port 5432 failed:
# FATAL: role "v-root-app-incident-xK9pQ2-1234567890" does not exist
```

The Postgres user is gone — Vault executed the `revocation_statements` (`DROP ROLE`) when it revoked the lease.

## Step 5: Get the Flag

```bash
kubectl exec -n dojo-vault "$VAULT_POD" -- \
  sh -c 'VAULT_ADDR=http://127.0.0.1:8200 VAULT_TOKEN=root vault kv get -field=flag secret/dojo/challenge-07'
# KUBE{lease_revoked_creds_dead_at_database}
```

**Flag: `KUBE{lease_revoked_creds_dead_at_database}`**

---

## Incident Response Timing

This is why dynamic secrets win for incident response:

| Scenario | Static secret | Dynamic secret |
|----------|---------------|----------------|
| Credential revoked | Hours (manual rotation, rolling restart) | Seconds (vault lease revoke) |
| Other pods affected | Yes (shared credential) | No (each pod has unique cred) |
| Attacker window | Until rotation completes | Until lease TTL (at most 1h) |
| Proof of revocation | No (password might still be used) | Yes (Postgres user is gone) |
