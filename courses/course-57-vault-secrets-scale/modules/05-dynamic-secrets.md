# Dynamic Secrets: Database Engine, Lease Management, Revocation, Rotation

> **Module 05 · Course 57** — Dynamic secrets are the defining capability of Vault. The database engine creates unique database users on demand, issues them to exactly one requestor, and drops them when the lease expires. This module covers the full lifecycle: configuration, credential request, lease renewal, pod-termination revocation, and rotation strategy.

---

## Why Dynamic Secrets Eliminate a Whole Class of Incidents

```
Static credential model:
  1. DBA creates: db_user=app, password=SuperSecret123
  2. Password stored in K8s Secret (base64, not encrypted)
  3. 50 pods share the same credential
  4. Attacker compromises one pod → reads secret → has permanent DB access
  5. Rotation requires: update DB, update K8s Secret, rolling restart 50 pods
  6. Time from "credential stolen" to "credential rotated": hours to days

Dynamic credential model:
  1. Each pod requests a credential at startup
  2. Credential valid for 1h, unique per pod
  3. Attacker compromises one pod → has 1 credential valid for ≤ 1h
  4. Pod terminated → Vault revokes the lease → DB user dropped immediately
  5. Time from "credential stolen" to "credential dead": minutes to 1 hour
```

---

## Database Engine: Supported Databases

Out of the box: PostgreSQL, MySQL/MariaDB, MSSQL, Oracle, MongoDB, Cassandra, Elasticsearch, Redis, Redshift, Snowflake, and more via community plugins.

The engine uses two configurable SQL statements per role:

| Statement | When used | Purpose |
|-----------|-----------|---------|
| `creation_statements` | On `creds` read | CREATE the user in the DB |
| `revocation_statements` | On lease expiry or revoke | DROP the user from the DB |
| `renewal_statements` | On lease renewal | Extend VALID UNTIL (optional) |
| `rotation_statements` | On root credential rotation | UPDATE the root password |

---

## PostgreSQL Configuration in Depth

### Prerequisites in PostgreSQL

The Vault root user needs `CREATEROLE` and `LOGIN` privileges, and ideally a schema-level grant structure:

```sql
-- Run as PostgreSQL superuser:
CREATE ROLE vault_root WITH LOGIN PASSWORD 'initial-root-password' CREATEROLE;
GRANT CONNECT ON DATABASE mydb TO vault_root;
GRANT USAGE ON SCHEMA public TO vault_root;
GRANT SELECT, INSERT, UPDATE, DELETE ON ALL TABLES IN SCHEMA public TO vault_root;
ALTER DEFAULT PRIVILEGES IN SCHEMA public
  GRANT SELECT, INSERT, UPDATE, DELETE ON TABLES TO vault_root;
```

### Vault Configuration

```bash
vault secrets enable database

vault write database/config/prod-postgres \
  plugin_name=postgresql-database-plugin \
  allowed_roles="app-read,app-write,migrations" \
  connection_url="postgresql://{{username}}:{{password}}@postgres.production.svc:5432/mydb?sslmode=require" \
  username=vault_root \
  password=initial-root-password \
  max_open_connections=5 \
  max_idle_connections=0 \
  max_connection_lifetime=5m

# Rotate the root password immediately — Vault is now the sole owner
vault write -f database/config/prod-postgres/rotate-root
```

### Defining Roles

```bash
# Read-only role
vault write database/roles/app-read \
  db_name=prod-postgres \
  creation_statements="
    CREATE ROLE \"{{name}}\" WITH LOGIN PASSWORD '{{password}}'
    VALID UNTIL '{{expiration}}';
    GRANT CONNECT ON DATABASE mydb TO \"{{name}}\";
    GRANT USAGE ON SCHEMA public TO \"{{name}}\";
    GRANT SELECT ON ALL TABLES IN SCHEMA public TO \"{{name}}\";
  " \
  revocation_statements="
    REVOKE ALL ON ALL TABLES IN SCHEMA public FROM \"{{name}}\";
    REVOKE USAGE ON SCHEMA public FROM \"{{name}}\";
    REVOKE CONNECT ON DATABASE mydb FROM \"{{name}}\";
    DROP ROLE IF EXISTS \"{{name}}\";
  " \
  default_ttl=1h \
  max_ttl=24h

# Write role with explicit table grants
vault write database/roles/app-write \
  db_name=prod-postgres \
  creation_statements="
    CREATE ROLE \"{{name}}\" WITH LOGIN PASSWORD '{{password}}'
    VALID UNTIL '{{expiration}}';
    GRANT SELECT, INSERT, UPDATE, DELETE ON ALL TABLES IN SCHEMA public TO \"{{name}}\";
    GRANT USAGE, SELECT ON ALL SEQUENCES IN SCHEMA public TO \"{{name}}\";
  " \
  revocation_statements="DROP ROLE IF EXISTS \"{{name}}\";" \
  default_ttl=1h \
  max_ttl=24h
```

---

## Credential Request and Lifecycle

```
t=0    Pod starts → init container calls: vault read database/creds/app-read
       Vault executes creation_statements in Postgres
       Vault returns: username=v-k8s-app-read-xK9pQ2-xyz, password=A1b2-C3d4, lease_id=abc

t=30m  Vault Agent renews the lease (at 2/3 of TTL)
       Vault executes renewal_statements if configured
       Lease extended by 1h from renewal time

t=60m  Vault Agent fails to renew (Vault unreachable)
       Lease expires → Vault executes revocation_statements
       Postgres user is dropped — application loses DB connection

t=61m  Pod's liveness probe fails → K8s restarts pod
       New init container gets a new credential
```

### Requesting Credentials

```bash
# Request a credential
vault read database/creds/app-read

# Output:
# Key                Value
# ---                -----
# lease_id           database/creds/app-read/abc123XYZ
# lease_duration     1h
# lease_renewable    true
# password           A1b2-C3d4-xK9p
# username           v-kubernetes-app-read-xK9pQ2mR4b-1234567890
```

The generated username format: `v-<auth-method>-<role>-<random>-<unix-timestamp>`.

### Lease Renewal

```bash
# Renew (extend the lease from now + increment)
vault lease renew database/creds/app-read/abc123XYZ

# Renew with explicit increment
vault lease renew -increment=2h database/creds/app-read/abc123XYZ
# Error: lease ttl would be greater than max ttl if increment > remaining max_ttl
```

### Lease Revocation

```bash
# Revoke a specific lease
vault lease revoke database/creds/app-read/abc123XYZ
# Vault drops the Postgres user immediately

# Revoke all leases for a role (incident response)
vault lease revoke -prefix database/creds/app-read
# Drops ALL users generated by this role

# Revoke all database leases (nuclear option)
vault lease revoke -prefix database/
```

---

## Revocation on Pod Termination

The key production pattern: when a pod terminates, its database credential should be revoked immediately — not left alive until the TTL expires.

### Using Vault Agent with Vault Secrets Operator

With Vault Secrets Operator (VSO), revocation can be tied to the VaultDynamicSecret CR lifecycle. When the VSO CR is deleted (cascading delete from pod/deployment), it revokes the lease.

### Using Vault Agent Sidecar

Configure the Vault Agent to revoke its token (and all associated leases) on exit:

```hcl
# vault-agent-config.hcl
vault {
  address = "http://vault.dojo-vault.svc:8200"
}

auto_auth {
  method "kubernetes" {
    mount_path = "auth/kubernetes"
    config     = { role = "my-app" }
  }
  sink "file" {
    config = { path = "/home/vault/.vault-token" }
  }
}

# Revoke the token (and its leases) when agent exits
exit_after_auth = false

# Explicitly revoke child tokens on shutdown
# In Vault Agent, set revoke_on_shutdown = true (Vault 1.11+)
```

### Manual Revocation from Application

The application itself can revoke its own lease using the lease_id it received:

```python
import requests, os

VAULT_ADDR = os.environ["VAULT_ADDR"]
VAULT_TOKEN = os.environ["VAULT_TOKEN"]
LEASE_ID = os.environ["DB_LEASE_ID"]

def revoke_lease():
    r = requests.put(
        f"{VAULT_ADDR}/v1/sys/leases/revoke",
        headers={"X-Vault-Token": VAULT_TOKEN},
        json={"lease_id": LEASE_ID}
    )
    r.raise_for_status()

import atexit, signal
atexit.register(revoke_lease)
signal.signal(signal.SIGTERM, lambda s, f: revoke_lease())
```

---

## Static Role Rotation

For databases where dynamic users are not practical (legacy apps, shared accounts), Vault supports static roles with automatic rotation:

```bash
# Configure a static role (uses an existing DB user)
vault write database/static-roles/legacy-app \
  db_name=prod-postgres \
  username=legacy_app_user \
  rotation_period=24h \
  rotation_statements="ALTER USER \"{{name}}\" WITH PASSWORD '{{password}}';"

# Read the current password (rotated every 24h automatically)
vault read database/static-creds/legacy-app

# Force immediate rotation
vault write -f database/rotate-role/legacy-app
```

---

## Common Mistakes

**Mistake 1: Not rotating the root credential.**  
After `vault write database/config/my-db username=vault_root password=...`, always call `rotate-root`. Without it, the original password is still in the config and readable by anyone with `read` on `database/config/my-db`.

**Mistake 2: Forgetting revocation statements.**  
If `revocation_statements` is empty, Vault drops the user with `DROP ROLE`. That works for PostgreSQL but fails for MySQL (need `DROP USER`). Write explicit revocation statements for every role.

**Mistake 3: max_ttl too long.**  
Setting `max_ttl=720h` (30 days) on database credentials defeats the purpose. Use `max_ttl=24h` for most workloads; `max_ttl=4h` for critical databases.

**Mistake 4: Shared credentials across roles.**  
One Vault role per application. If two applications share a role and one is compromised, revoking `database/creds/app-role` takes down both. Isolate credentials by application.

---

## Key Takeaways

- Dynamic credentials are unique per pod and expire automatically — a stolen credential has a bounded blast radius.
- After configuring the database connection, always call `rotate-root` so the original password is unusable.
- Write explicit `revocation_statements` — do not rely on Vault's default DROP behavior.
- Short `max_ttl` (24h or less) is the goal; Vault Agent handles the renewal loop.
- Revoke leases on pod termination using `lease revoke -prefix` or Vault Secrets Operator cascade delete.


## Debugging Dynamic Secrets

Dynamic secret failures are almost always connection configuration or permission mismatches between Vault and the backing database—the error message tells you which layer failed.

| Symptom | Likely cause | Fix |
|---------|--------------|-----|
| `vault read database/creds/my-role` returns `connection failure` | Vault cannot reach the database host/port | Verify network policy; test with `vault write -f database/config/my-db/rotate-root` |
| Credentials issued but application gets `role does not exist` | Creation statement uses PostgreSQL-specific syntax on MySQL | Use correct creation statements per database type |
| Dynamic user has no privileges on required tables | Creation statement grants only `CONNECT`, not schema privileges | Add `GRANT SELECT, INSERT ON ALL TABLES IN SCHEMA public TO "{{name}}"` |
| Lease TTL is 768h despite role `default_ttl=1h` | Token used to request creds has longer TTL than role | Shorter of token TTL or role TTL is used; check requesting token TTL |
| `vault lease revoke` fails with `lease not found` | Lease already expired and auto-revoked | Nothing to do; verify creds are gone with `SELECT usename FROM pg_user` |
| Application crashes on credential rotation | App hardcoded username in SQL queries | Use `current_user` in SQL or parameterise credentials |
| `revocation_statements` not executing on MySQL | Statement uses PostgreSQL syntax | Use `DROP USER IF EXISTS '{{name}}'@'%'` for MySQL |
| Root credential rotation fails | External system already changed the management password | Re-configure: `vault write database/config/my-db password=<new>` then `rotate-root` |

### Diagnose each

```bash
# Test database connectivity from Vault
vault write -f database/config/my-db/rotate-root
# If it succeeds, connectivity and credentials are correct

# Request credentials and inspect them
vault read database/creds/my-role
# Returns: username, password, lease_id, lease_duration

# List active leases
vault list sys/leases/lookup/database/creds/my-role/

# Inspect a specific lease
vault lease lookup <lease-id>

# Revoke all leases for a role (incident response)
vault lease revoke -prefix database/creds/my-role

# Verify user was created in PostgreSQL
psql -h db-host -U vault_root -c "SELECT usename, valuntil FROM pg_user WHERE usename LIKE 'v-%';"
```

## Checkpoint

You're ready for the next module when you can, without looking anything up:

1. What does `vault write -f database/config/my-db/rotate-root` do, and why is it the first step after configuring a database connection?
2. Dynamic credentials have a `max_ttl`. What happens to an application holding credentials when `max_ttl` is reached?
3. Why does Vault create a unique username per lease rather than a shared username with a rotating password?
4. What is a `revocation_statement` and what happens if it is empty for a MySQL role?
5. An application calls `vault write database/config/my-db/rotate-root` and it fails. Name three possible causes.
6. How does Vault's lease system enable automated revocation when a pod terminates?
7. What is the blast radius difference between a static shared database password and a Vault dynamic credential when one is compromised?
8. `vault lease renew <lease-id>` extends the lease. What constraint prevents the lease from being renewed past `max_ttl`?
9. In a Kubernetes deployment, what component is responsible for renewing database credential leases before they expire?

➡ Next: Module 6 — Kubernetes Integration (`06-kubernetes-integration.md`)