# PKI: Intermediate CA Signed by Vault Root

Your team needs TLS for every internal service with 24-hour certificates. Manual certificate issuance is dead. You will build a two-tier CA inside Vault: a root CA that signs only intermediate CAs, and an intermediate CA that issues leaf certificates for services.

## Tasks

1. Enable PKI at `pki/` with max lease TTL of 10 years (87600h)
2. Generate a self-signed root CA: CN="Dojo Root CA", ttl=87600h
3. Enable PKI at `pki_int/` with max lease TTL of 5 years (43800h)
4. Generate a CSR from the intermediate: CN="Dojo Intermediate CA"
5. Sign the CSR with the root CA at `pki/root/sign-intermediate`
6. Import the signed certificate into `pki_int/intermediate/set-signed`
7. Create a role `dojo-services` on `pki_int/` allowing `*.dojo-vault.svc.cluster.local`
8. Issue a leaf certificate for `api.dojo-vault.svc.cluster.local`

## Verifier Checks

- `pki_int/issuer/default` has an issuer chain (not empty)
- The issuer's CN contains "Intermediate" (confirms the intermediate is set)
- The issuer's CA chain contains "Root CA" (confirms it was signed by the root)
- A leaf cert can be issued from `pki_int/issue/dojo-services` for `api.dojo-vault.svc.cluster.local`

The flag is at `secret/dojo/challenge-04`, field `flag`.

## Rules of Engagement

- Namespace: `dojo-vault`
- Vault root token: `root`
- Root CA mount: `pki`
- Intermediate CA mount: `pki_int`
- Intermediate role name: `dojo-services`
- Allowed domain: `dojo-vault.svc.cluster.local`
