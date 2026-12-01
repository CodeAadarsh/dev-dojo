# Secrets Engines: KV v2, Database, PKI, Transit

> **Module 03 · Course 57** — Secrets engines are the plugins that generate, store, or transform secrets. Each engine is mounted at a path; every read or write to that path goes through the engine. This module covers the four engines that account for 90% of real Vault usage, with a focus on operational detail that documentation rarely covers.

---

## KV v2: Versioned Key-Value Store

KV v2 adds versioning, soft delete, and metadata to the original KV store. Every write creates a new version; deleted versions remain on disk (soft-deleted) and can be recovered until explicitly destroyed.

### Mount and Use

```bash
# Enable at a custom path
vault secrets enable -path=secret kv-v2

# Write a secret (creates version 1)
vault kv put secret/app/config \
  db_password=hunter2 \
  api_key=abc123

# Write again (creates version 2)
vault kv put secret/app/config \
  db_password=newpass \
  api_key=abc123

# Read current version
vault kv get secret/app/config

# Read a specific version
vault kv get -version=1 secret/app/config

# List secrets at a path
vault kv list secret/app/
```

### Versioning Internals

```
secret/metadata/app/config   ← metadata key: current_version, max_versions, ...
secret/data/app/config       ← actual data, indexed by version number
                               version 1: { db_password: "hunter2", created: "..." }
                               version 2: { db_password: "newpass",  created: "..." }
```

The metadata path is writable separately — you can configure per-secret settings without changing the data:

```bash
# Set max versions to keep (older versions auto-destroyed)
vault kv metadata put -max-versions=5 secret/app/config

# Set a delete-version-after TTL
vault kv metadata put -delete-version-after=720h secret/app/config
```

### Soft Delete vs Hard Destroy

```bash
# Soft delete version 2 (data hidden, metadata kept, recoverable)
vault kv delete secret/app/config
# or specific versions:
vault kv delete -versions=2 secret/app/config

# Undelete (recover a soft-deleted version)
vault kv undelete -versions=2 secret/app/config

# Hard destroy (data gone permanently, cannot be recovered)
vault kv destroy -versions=2 secret/app/config

# Destroy the entire secret and all versions
vault kv metadata delete secret/app/config
```

### Check Policies Required

| Operation | Capability on path |
|-----------|-------------------|
| `kv get` | `read` on `secret/data/app/*` |
| `kv put` | `create`, `update` on `secret/data/app/*` |
| `kv delete` | `delete` on `secret/data/app/*` |
| `kv destroy` | `update` on `secret/destroy/app/*` |
| `kv metadata` | `read`, `list` on `secret/metadata/app/*` |
| `kv undelete` | `update` on `secret/undelete/app/*` |

A common policy mistake: granting only `read` on `secret/*` and wondering why `vault kv list` fails. List requires `list` capability on the metadata path, not the data path.

---

## Database Secrets Engine: Dynamic Credentials

The database engine generates unique, short-lived credentials on demand. The credentials are created in the actual database when requested, and revoked (dropped) when the lease expires or is revoked.

### Configuration with PostgreSQL

```bash
# Enable the engine
vault secrets enable database

# Configure the database connection
vault write database/config/my-postgres \
  plugin_name=postgresql-database-plugin \
  allowed_roles=app-read,app-write \
  connection_url="postgresql://{{username}}:{{password}}@postgres.production.svc:5432/mydb" \
  username=vault-root \
  password=vault-root-password

# Create a read-only role
vault write database/roles/app-read \
  db_name=my-postgres \
  creation_statements="CREATE ROLE \"{{name}}\" WITH LOGIN PASSWORD '{{password}}' \
    VALID UNTIL '{{expiration}}' IN ROLE readonly;" \
  revocation_statements="DROP ROLE IF EXISTS \"{{name}}\";" \
  default_ttl=1h \
  max_ttl=24h
```

### Requesting and Using Credentials

```bash
# Generate a new credential (creates the user in Postgres)
vault read database/creds/app-read

# Output:
# Key                Value
# ---                -----
# lease_id           database/creds/app-read/abc123
# lease_duration     1h
# lease_renewable    true
# password           A1b-random-C3d4
# username           v-kubernetes-app-read-xK9pQ2mR4b-1234567890

# Renew the lease (extend by increment)
vault lease renew database/creds/app-read/abc123

# Revoke before TTL (immediate credential drop in DB)
vault lease revoke database/creds/app-read/abc123
```

### Rotation of Root Credentials

After configuring the database connection with a root username/password, rotate those credentials so Vault is the only entity that knows them:

```bash
vault write -f database/config/my-postgres/rotate-root
# Vault generates a new root password, updates it in Postgres, stores the new one
# The original password is now invalid — nobody can use it
```

---

## PKI Secrets Engine: Certificates On Demand

The PKI engine is a full certificate authority inside Vault. It issues X.509 certificates for TLS, mTLS service meshes, and code signing — with automatic expiry and no manual renewal.

### Two-Tier CA Setup (Root + Intermediate)

```bash
# Step 1: Enable root CA at pki/ (kept offline in real deployments)
vault secrets enable -path=pki pki
vault secrets tune -max-lease-ttl=87600h pki  # 10 years

# Generate a self-signed root CA
vault write -field=certificate pki/root/generate/internal \
  common_name="Dojo Root CA" \
  ttl=87600h > /tmp/root-ca.crt

# Step 2: Enable intermediate CA at pki_int/
vault secrets enable -path=pki_int pki
vault secrets tune -max-lease-ttl=43800h pki_int  # 5 years

# Generate a CSR from the intermediate
vault write -format=json pki_int/intermediate/generate/internal \
  common_name="Dojo Intermediate CA" | python3 -c \
  "import sys,json; print(json.load(sys.stdin)['data']['csr'])" > /tmp/int-csr.csr

# Sign the CSR with the root CA
vault write -format=json pki/root/sign-intermediate \
  csr=@/tmp/int-csr.csr \
  format=pem_bundle \
  ttl=43800h | python3 -c \
  "import sys,json; print(json.load(sys.stdin)['data']['certificate'])" > /tmp/signed-int.pem

# Import the signed certificate back into the intermediate
vault write pki_int/intermediate/set-signed \
  certificate=@/tmp/signed-int.pem
```

### Certificate Roles and Issuance

```bash
# Create a role that controls what subjects can be in certs
vault write pki_int/roles/api-server \
  allowed_domains="api.production.svc.cluster.local,*.api.production.svc" \
  allow_subdomains=true \
  max_ttl=72h

# Issue a certificate
vault write pki_int/issue/api-server \
  common_name="api.production.svc.cluster.local" \
  alt_names="api-v2.production.svc.cluster.local" \
  ttl=24h

# Output includes:
# certificate (PEM), issuing_ca, private_key, serial_number, expiration
```

### Certificate Revocation

```bash
# Revoke by serial number
vault write pki_int/revoke serial_number=<serial>

# Generate and publish a CRL
vault write pki_int/crl/rotate

# Configure automatic CRL and OCSP
vault write pki_int/config/urls \
  issuing_certificates="https://vault.internal:8200/v1/pki_int/ca" \
  crl_distribution_points="https://vault.internal:8200/v1/pki_int/crl" \
  ocsp_servers="https://vault.internal:8200/v1/pki_int/ocsp"
```

### cert-manager Integration

cert-manager's Vault issuer requests certificates via the PKI engine on behalf of pods:

```yaml
apiVersion: cert-manager.io/v1
kind: ClusterIssuer
metadata:
  name: vault-issuer
spec:
  vault:
    path: pki_int/sign/api-server
    server: http://vault.dojo-vault.svc:8200
    auth:
      kubernetes:
        role: cert-manager
        mountPath: /v1/auth/kubernetes
        secretRef:
          name: cert-manager-vault-token
          key: token
```

```yaml
apiVersion: cert-manager.io/v1
kind: Certificate
metadata:
  name: api-server-tls
spec:
  secretName: api-server-tls
  issuerRef:
    name: vault-issuer
    kind: ClusterIssuer
  dnsNames:
    - api.production.svc.cluster.local
  duration: 24h
  renewBefore: 4h
```

---

## Transit Secrets Engine: Encryption as a Service

Transit does not store data. It wraps cryptographic operations — encrypt, decrypt, sign, verify, generate HMAC — around named keys that live in Vault. Applications never handle the raw key material; they send plaintext and receive ciphertext.

```bash
# Enable the engine
vault secrets enable transit

# Create an encryption key (AES-256-GCM96 by default)
vault write -f transit/keys/app-data

# Encrypt (plaintext must be base64-encoded)
PLAINTEXT=$(printf '%s' 'sensitive-value' | base64)
CIPHERTEXT=$(vault write -field=ciphertext transit/encrypt/app-data \
  plaintext="$PLAINTEXT")
# vault:v1:abc123XYZ...  (ciphertext, versioned)

# Decrypt
DECODED=$(vault write -field=plaintext transit/decrypt/app-data \
  ciphertext="$CIPHERTEXT" | base64 -d)
echo "$DECODED"  # sensitive-value
```

### Key Rotation

```bash
# Rotate the key — new encryptions use the new version
vault write -f transit/keys/app-data/rotate

# Old ciphertext (vault:v1:...) still decrypts correctly — Vault keeps old key versions
# Rewrap ciphertext to the new key version
vault write transit/rewrap/app-data ciphertext="$CIPHERTEXT"
# Returns: vault:v2:newciphertexthash...

# Set minimum decryption version (disable old key versions)
vault write transit/keys/app-data/config min_decryption_version=2
```

### Key Types

| Key type | Use case |
|----------|----------|
| `aes256-gcm96` | Symmetric encryption (default) |
| `chacha20-poly1305` | Symmetric encryption, mobile-friendly |
| `rsa-2048` / `rsa-4096` | Asymmetric encryption, signing |
| `ecdsa-p256` | Signing (JWT, code signing) |
| `ed25519` | Signing, faster than ECDSA |

```bash
# Create an ECDSA signing key
vault write -f transit/keys/signing-key type=ecdsa-p256

# Sign arbitrary data
vault write transit/sign/signing-key \
  input="$(printf '%s' 'data-to-sign' | base64)" \
  hash_algorithm=sha2-256

# Verify a signature
vault write transit/verify/signing-key \
  input="$(printf '%s' 'data-to-sign' | base64)" \
  signature="vault:v1:MEQCIAbc..."
```

---

## Secrets Engine Comparison

| Engine | Stores data | Generated on request | Use case |
|--------|-------------|---------------------|----------|
| KV v2 | Yes (versioned) | No | Config, API keys, certs |
| Database | No | Yes | DB credentials |
| PKI | No | Yes | TLS certificates |
| Transit | No (keys only) | No | Encryption operations |

---

## Key Takeaways

- KV v2 gives versioning, soft delete, and metadata — always use `kv-v2`, not `kv`.
- The database engine creates credentials in the actual database at request time — the application never manages passwords.
- PKI issuance with short TTLs eliminates certificate rotation toil; cert-manager bridges Vault PKI into Kubernetes.
- Transit makes your database, Kafka messages, or S3 objects encrypted without your app ever seeing a key.
