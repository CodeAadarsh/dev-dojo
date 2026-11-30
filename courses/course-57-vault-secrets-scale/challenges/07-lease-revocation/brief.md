# Lease Revocation: Kill Dynamic Credentials

Your security team detected a compromised pod. The pod had a dynamic Postgres credential from Vault. You need to revoke the lease immediately — the credential must stop working in the database before the attacker can use it further.

Setup creates:
- PostgreSQL in `dojo-vault` namespace
- Vault with database engine configured
- A live dynamic credential written to `secret/dojo/live-creds` (username and password)
- The lease_id written to `secret/dojo/live-lease`

Your job:
1. Read the live credential and lease_id from the KV secrets
2. Confirm the credential currently works (psql connects successfully)
3. Revoke the lease using `vault lease revoke <lease_id>`
4. Confirm the credential NO LONGER works (psql connection refused/fails)
5. The flag becomes available after revocation is verified

## Verifier Logic

The verifier:
1. Reads `secret/dojo/live-creds` for the generated username/password
2. Reads `secret/dojo/live-lease` for the lease_id
3. Checks whether the Postgres user still exists using `\du` via psql as the superuser
4. If the user is gone (revoked), the flag is returned

This simulates a real incident response: an attacker stole a credential, you detected it, and you revoked it in under 5 minutes — the attacker's session is dead.

## Commands

```bash
# Read the live credential
vault kv get secret/dojo/live-creds
vault kv get secret/dojo/live-lease

# Revoke the lease
vault lease revoke <lease_id>

# Or revoke all credentials for the role (broader blast radius for this scenario)
vault lease revoke -prefix database/creds/app-incident
```

## Rules of Engagement

- Namespace: `dojo-vault`
- Vault root token: `root`
- Postgres pod: label `app=postgres`
- Role name: `app-incident`
- KV path for live credential: `secret/dojo/live-creds`
- KV path for lease_id: `secret/dojo/live-lease`
