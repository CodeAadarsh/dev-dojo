# Dynamic Postgres Credentials via Database Engine

Your team is migrating a legacy service that embeds a hardcoded Postgres password. The new design generates unique 1-hour credentials per pod via Vault's database secrets engine — no shared password, automatic expiry.

Setup deploys both Vault and PostgreSQL in `dojo-vault` namespace. Your job is to wire up the database engine and prove the generated credentials work.

## Tasks

1. Enable the `database` secrets engine in Vault
2. Configure the `postgresql-database-plugin` connection to the Postgres pod
3. Rotate the root credential immediately after configuration
4. Create a Vault role `app-read` with:
   - `CREATE ROLE "{{name}}" WITH LOGIN PASSWORD '{{password}}' VALID UNTIL '{{expiration}}';`
   - `REVOKE ALL ON ALL TABLES IN SCHEMA public FROM "{{name}}"; DROP ROLE IF EXISTS "{{name}}";`
   - `default_ttl=1h`, `max_ttl=24h`
5. Request a credential: `vault read database/creds/app-read`
6. Verify the credential works by connecting to Postgres

## Connection Details

Postgres is running at `postgres.dojo-vault.svc:5432`, database `appdb`, superuser `vaultroot`.

The initial `vaultroot` password will be in the setup output. After rotating, Vault owns the credential.

## Verifier Checks

- `database/config/prod-postgres` has `plugin_name=postgresql-database-plugin`
- `database/roles/app-read` exists with `max_ttl >= 1h`
- Requesting `database/creds/app-read` returns a username + password
- The generated user can connect to Postgres and run `SELECT 1`

The flag is at `secret/dojo/challenge-03`, field `flag`.

## Rules of Engagement

- Namespace: `dojo-vault`
- Vault root token: `root`
- Postgres connection string: `postgresql://vaultroot:<password>@postgres.dojo-vault.svc:5432/appdb`
- Config name to use: `prod-postgres`
- Role name to use: `app-read`
