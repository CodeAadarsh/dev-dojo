# PKI Certificates: Intermediate CA, Roles, TTL, Revocation, cert-manager

> **Module 04 · Course 57** — The PKI secrets engine replaces a manual CA + certificate workflow with an API. The hardest part is not the CLI commands — it's understanding why a two-tier CA structure is necessary, how TTL strategy eliminates rotation toil, and how to wire everything to cert-manager so pods get TLS without humans in the loop.

---

## Why Vault PKI?

Traditional certificate lifecycle:

```
Dev opens Jira ticket → CA team generates cert → 2-day wait → 2-year cert
                         (cert valid 2 years, manual renewal reminder)
                         18 months later: "oh no, it expired in prod"
```

Vault PKI lifecycle:

```
Pod starts → cert-manager requests cert from Vault → cert issued in <1s
            cert valid 24h, renewBefore=4h → cert-manager auto-renews
            If Vault is unreachable: cert-manager retries with backoff
```

Short-lived certificates (hours, not years) are safer because:
1. No CRL check required — the certificate simply expires.
2. Compromise window is bounded.
3. No human rotation process to forget.

---

## Two-Tier CA Design

A two-tier CA separates the root CA (high-trust, rarely used) from the intermediate CA (operational, issues daily certs).

```
Root CA (pki/)
  │  Self-signed, offline in production
  │  10-year validity
  │  Signs only: intermediate CA certificates
  │
  └── Intermediate CA (pki_int/)
        │  Signed by root CA
        │  5-year validity
        │  Issues: leaf certificates for services
        │
        ├── api-server.production.svc  (24h)
        ├── worker.production.svc      (24h)
        └── postgres.production.svc   (24h)
```

In a real production deployment, the root CA is generated offline (not in Vault), the root CA cert is imported into Vault as a trusted CA, and only the intermediate CA is active in Vault. This isolates the root key from the network entirely.

For Kubernetes-only deployments, generating both in Vault is acceptable — just disable the root CA's ability to issue leaf certs:

```bash
# Root CA can only sign intermediates — not leaf certs
vault write pki/roles/root-only \
  allow_any_name=true \
  enforce_hostnames=false \
  max_ttl=43800h \
  no_store=true \
  key_usage="CertSign,CRLSign"
  # No ServerAuth, no ClientAuth extended key usages
```

---

## Detailed Setup: Root → Intermediate

```bash
# 1. Mount and tune root CA
vault secrets enable -path=pki pki
vault secrets tune -max-lease-ttl=87600h pki

# 2. Generate root CA (internal = Vault generates and holds the key)
vault write -format=json pki/root/generate/internal \
  common_name="Dojo Root CA" \
  key_type=rsa \
  key_bits=4096 \
  ttl=87600h \
  | python3 -c "import sys,json; print(json.load(sys.stdin)['data']['certificate'])" \
  > root-ca.crt

# 3. Configure root CA URLs
vault write pki/config/urls \
  issuing_certificates="http://vault.dojo-vault.svc:8200/v1/pki/ca" \
  crl_distribution_points="http://vault.dojo-vault.svc:8200/v1/pki/crl"

# 4. Mount and tune intermediate CA
vault secrets enable -path=pki_int pki
vault secrets tune -max-lease-ttl=43800h pki_int

# 5. Generate intermediate CSR
vault write -format=json pki_int/intermediate/generate/internal \
  common_name="Dojo Intermediate CA" \
  key_type=rsa \
  key_bits=2048 \
  | python3 -c "import sys,json; print(json.load(sys.stdin)['data']['csr'])" \
  > int.csr

# 6. Sign the CSR with the root CA
vault write -format=json pki/root/sign-intermediate \
  csr=@int.csr \
  format=pem_bundle \
  ttl=43800h \
  | python3 -c "import sys,json; print(json.load(sys.stdin)['data']['certificate'])" \
  > signed-int.pem

# 7. Import the signed certificate back into the intermediate
vault write pki_int/intermediate/set-signed \
  certificate=@signed-int.pem

# 8. Configure intermediate CA URLs
vault write pki_int/config/urls \
  issuing_certificates="http://vault.dojo-vault.svc:8200/v1/pki_int/ca" \
  crl_distribution_points="http://vault.dojo-vault.svc:8200/v1/pki_int/crl" \
  ocsp_servers="http://vault.dojo-vault.svc:8200/v1/pki_int/ocsp"
```

---

## Certificate Roles

A role is a named set of constraints on what certificates can be issued through it. No role, no cert issuance.

```bash
vault write pki_int/roles/production-services \
  allowed_domains="production.svc.cluster.local,*.production.svc.cluster.local" \
  allow_subdomains=true \
  allow_glob_domains=true \
  allow_bare_domains=false \
  key_type=rsa \
  key_bits=2048 \
  max_ttl=72h \
  require_cn=true \
  server_flag=true \
  client_flag=true
```

Key role parameters:

| Parameter | Purpose |
|-----------|---------|
| `allowed_domains` | Whitelist of domains the CN and SANs must match |
| `allow_subdomains` | Allow `*.example.com` in cert |
| `max_ttl` | Hard ceiling on issued cert TTL |
| `server_flag` / `client_flag` | Extended Key Usage: TLS server auth / client auth |
| `require_cn` | Enforce non-empty Common Name |
| `no_store` | Don't store issued certs in Vault (reduces storage, certs are issued-and-forgotten) |

---

## Issuing Certificates

```bash
# Issue a 24-hour cert
vault write pki_int/issue/production-services \
  common_name="api.production.svc.cluster.local" \
  alt_names="api-v2.production.svc.cluster.local,api" \
  ttl=24h \
  format=pem

# Issue and immediately save to files
vault write pki_int/issue/production-services \
  common_name="api.production.svc.cluster.local" \
  ttl=24h \
  -format=json | python3 -c "
import sys, json
d = json.load(sys.stdin)['data']
open('tls.crt','w').write(d['certificate'] + '\n' + d['issuing_ca'])
open('tls.key','w').write(d['private_key'])
"
```

---

## TTL Strategy

| Use case | Recommended TTL | Why |
|----------|----------------|-----|
| Kubernetes service mesh (mTLS) | 24h, renewBefore 4h | Frequent rotation, cert-manager handles it |
| External API (internet-facing) | 90 days | Let's Encrypt default; balance renewal cost |
| Database TLS | 7 days | Less frequent, still automated |
| Client certificates (zero trust) | 1h | Short window limits blast radius |
| Intermediate CA | 5 years | Signed offline, rotation is a planned event |

Short TTLs work because cert-manager (or Vault Agent) renews automatically. The question is not "how short can I go?" but "how often can my renewal infrastructure sustain?"

---

## Certificate Revocation

When a cert must be invalidated before TTL (compromised private key, decommissioned service):

```bash
# Get the serial number
vault write pki_int/issue/production-services \
  common_name="api.production.svc.cluster.local" ttl=24h \
  -format=json | python3 -c \
  "import sys,json; print(json.load(sys.stdin)['data']['serial_number'])"
# 7f:ab:cd:ef:...

# Revoke by serial number
vault write pki_int/revoke serial_number="7f:ab:cd:ef:..."

# Force CRL regeneration
vault write -f pki_int/crl/rotate

# OCSP endpoint (Vault serves OCSP responses automatically at /v1/pki_int/ocsp)
# Configure clients to check: http://vault.internal:8200/v1/pki_int/ocsp
```

For short-lived certificates (< 24h), revocation is rarely necessary — the cert expires before an attacker can abuse it. Revocation matters for long-lived certs or when a private key is confirmed compromised.

---

## cert-manager Integration

cert-manager watches `Certificate` CRDs, requests certs from configured issuers, stores them in Kubernetes Secrets, and renews before `renewBefore` elapses.

### Vault Issuer Setup

```yaml
# ServiceAccount for cert-manager to authenticate to Vault
apiVersion: v1
kind: ServiceAccount
metadata:
  name: vault-issuer-sa
  namespace: cert-manager
---
# RBAC: allow cert-manager's SA to read its own token
apiVersion: rbac.authorization.k8s.io/v1
kind: ClusterRoleBinding
metadata:
  name: role-tokenreview-binding
roleRef:
  apiGroup: rbac.authorization.k8s.io
  kind: ClusterRole
  name: system:auth-delegator
subjects:
  - kind: ServiceAccount
    name: vault-issuer-sa
    namespace: cert-manager
---
# Vault role mapped to this SA
# vault write auth/kubernetes/role/cert-manager
#   bound_service_account_names=vault-issuer-sa
#   bound_service_account_namespaces=cert-manager
#   policies=pki-policy
#   ttl=20m
---
apiVersion: cert-manager.io/v1
kind: ClusterIssuer
metadata:
  name: vault-pki-int
spec:
  vault:
    path: pki_int/sign/production-services
    server: http://vault.dojo-vault.svc:8200
    auth:
      kubernetes:
        role: cert-manager
        mountPath: /v1/auth/kubernetes
        serviceAccountRef:
          name: vault-issuer-sa
```

### Requesting a Certificate

```yaml
apiVersion: cert-manager.io/v1
kind: Certificate
metadata:
  name: api-server-tls
  namespace: production
spec:
  secretName: api-server-tls
  issuerRef:
    name: vault-pki-int
    kind: ClusterIssuer
  commonName: api.production.svc.cluster.local
  dnsNames:
    - api.production.svc.cluster.local
    - api
  duration: 24h
  renewBefore: 4h
```

Resulting Kubernetes Secret:

```
api-server-tls
  tls.crt  → leaf cert + intermediate chain (PEM)
  tls.key  → private key (PEM)
  ca.crt   → root CA (PEM)
```

Mount the secret in pods:

```yaml
volumes:
  - name: tls
    secret:
      secretName: api-server-tls
containers:
  - name: api
    volumeMounts:
      - name: tls
        mountPath: /etc/tls
        readOnly: true
    # TLS config: certFile=/etc/tls/tls.crt, keyFile=/etc/tls/tls.key
```

---

## Verifying the Certificate Chain

```bash
# Check the issued cert
openssl x509 -in tls.crt -text -noout | grep -A2 "Issuer\|Subject\|Not After"

# Verify the chain
openssl verify -CAfile root-ca.crt -untrusted signed-int.pem tls.crt

# Check the OCSP status
openssl ocsp \
  -issuer signed-int.pem \
  -cert tls.crt \
  -url http://vault.dojo-vault.svc:8200/v1/pki_int/ocsp \
  -text
```

---

## Key Takeaways

- Two-tier CA design (root offline, intermediate active) limits blast radius if the intermediate is compromised.
- Short TTLs (24h for services) make CRL checks unnecessary — the cert simply expires before it can be abused.
- Certificate roles enforce domain whitelists — a misconfigured service cannot issue certs for other services.
- cert-manager + Vault PKI gives fully automated, zero-toil certificate lifecycle with no human intervention.
- OCSP endpoints are served automatically by Vault — point your reverse proxies and gateways there for stapling.


## Debugging Vault PKI

PKI failures are often chain-of-trust issues—a cert issued by an intermediate that was not properly signed by the root, or a cert-manager CertificateRequest that fails silently due to a Vault role misconfiguration.

| Symptom | Likely cause | Fix |
|---------|--------------|-----|
| TLS handshake fails: `certificate verify failed` | Intermediate CA cert not served in the chain | Configure server to present full chain (cert + intermediate); verify with `openssl s_client` |
| cert-manager `CertificateRequest` stuck in `Pending` | Vault policy does not allow `pki_int/sign/my-role` | Add `capabilities = ["create", "update"]` on `pki_int/sign/<role>` path |
| `vault write pki_int/issue/my-role` returns 400 `no common name provided` | Missing `common_name` parameter | Always pass `common_name=<fqdn>` |
| Issued cert has wrong SANs | Role `allow_ip_sans` or `allow_bare_domains` not set | Update role to allow required SAN types |
| Cert expires in 87600h (10 years) | Role `max_ttl` not set; defaults to PKI mount max | Set `max_ttl=24h` on the role |
| CRL grows unboundedly | Old PKI mount never rotated its CRL | Run `vault write pki/crl/rotate`; set auto-rotate policy |
| `openssl verify` fails with `unable to get local issuer certificate` | Root CA not trusted on the validating machine | Add root CA cert to the system trust store or pass `-CAfile root.pem` |
| cert-manager VaultIssuer fails with `401 Unauthorized` | AppRole secret_id expired or token auth misconfigured | Renew secret_id; check cert-manager `vault.auth.tokenSecretRef` or `appRole` config |

### Diagnose each

```bash
# Inspect certificate chain from live endpoint
openssl s_client -connect my-service.example.com:443 -showcerts 2>/dev/null |   openssl x509 -noout -subject -issuer -dates

# Verify full chain against root CA
openssl verify -CAfile root-ca.crt -untrusted intermediate.crt leaf.crt

# Check cert-manager CertificateRequest status
kubectl describe certificaterequest -n my-namespace my-cert-xxxx |   grep -A5 "Conditions:"

# View Vault PKI role configuration
vault read pki_int/roles/my-service

# Check CRL and OCSP status
vault read pki_int/crl/rotate
openssl ocsp -issuer intermediate.pem -cert leaf.pem   -url http://vault.vault.svc:8200/v1/pki_int/ocsp -text 2>&1 | grep -E "good|revoked"
```

## Checkpoint

You're ready for the next module when you can, without looking anything up:

1. Why is a two-tier CA (offline root + active intermediate) preferred over a single-tier CA in production?
2. A cert issued by Vault is rejected with `certificate verify failed`. The cert itself is valid. What is missing?
3. cert-manager creates a `CertificateRequest` that stays in `Pending` for 10 minutes. What are the three places you look to diagnose this?
4. What does `vault write pki_int/intermediate/set-signed` do, and when must it be called?
5. PKI role `max_ttl=24h` is set. Why does a 24-hour TTL almost eliminate the need to monitor CRL endpoints?
6. What is the difference between `pki/issue/<role>` and `pki/sign/<role>`, and when would an application use each?
7. How does OCSP stapling differ from CRL, and which is more appropriate for high-traffic services?
8. `allow_subdomains=true` is set on a role with `allowed_domains=internal.example.com`. Can it issue for `internal.example.com` itself?
9. What Vault command exports the CA chain in PEM format for distribution to trust stores?

➡ Next: Module 5 — Dynamic Secrets (`05-dynamic-secrets.md`)