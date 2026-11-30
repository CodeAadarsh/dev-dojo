# Challenge 04: PKI Intermediate CA — Solution

## All commands run inside the Vault pod

```bash
VAULT_POD=$(kubectl get pod -n dojo-vault -l app=vault -o jsonpath='{.items[0].metadata.name}')
kubectl exec -n dojo-vault "$VAULT_POD" -- sh
export VAULT_ADDR=http://127.0.0.1:8200
export VAULT_TOKEN=root
```

## Step 1: Root CA

```bash
vault secrets enable -path=pki pki
vault secrets tune -max-lease-ttl=87600h pki

vault write pki/root/generate/internal \
  common_name="Dojo Root CA" \
  ttl=87600h
# certificate and issuing_ca printed
```

## Step 2: Intermediate CA — Generate CSR

```bash
vault secrets enable -path=pki_int pki
vault secrets tune -max-lease-ttl=43800h pki_int

# Generate CSR and save it
vault write -format=json pki_int/intermediate/generate/internal \
  common_name="Dojo Intermediate CA" \
  key_type=rsa key_bits=2048 \
  > /tmp/int-generate.json

# Extract CSR to a file
cat /tmp/int-generate.json | grep '"csr"' | \
  sed 's/.*"csr": "\(.*\)".*/\1/' | \
  sed 's/\\n/\n/g' > /tmp/int.csr
```

Alternative (using vault CLI piping directly):

```bash
vault write -field=csr pki_int/intermediate/generate/internal \
  common_name="Dojo Intermediate CA" > /tmp/int.csr
```

## Step 3: Sign the CSR with Root CA

```bash
vault write -field=certificate pki/root/sign-intermediate \
  csr=@/tmp/int.csr \
  format=pem_bundle \
  ttl=43800h \
  > /tmp/signed-int.pem
```

## Step 4: Import Signed Certificate

```bash
vault write pki_int/intermediate/set-signed \
  certificate=@/tmp/signed-int.pem
# Success! Data written to: pki_int/intermediate/set-signed
```

## Step 5: Create the Role

```bash
vault write pki_int/roles/dojo-services \
  allowed_domains="dojo-vault.svc.cluster.local" \
  allow_subdomains=true \
  max_ttl=72h \
  key_type=rsa \
  key_bits=2048
```

## Step 6: Issue a Test Certificate

```bash
vault write pki_int/issue/dojo-services \
  common_name="api.dojo-vault.svc.cluster.local" \
  ttl=1h

# Output includes: certificate, issuing_ca, private_key, serial_number
```

## Step 7: Verify the Chain

```bash
vault read -field=certificate pki_int/cert/ca | openssl x509 -noout -subject
# subject=CN = Dojo Intermediate CA

vault read -field=certificate pki/cert/ca | openssl x509 -noout -subject
# subject=CN = Dojo Root CA
```

## Get the Flag

```bash
vault kv get -field=flag secret/dojo/challenge-04
# KUBE{pki_intermediate_ca_signed_by_root}
```

**Flag: `KUBE{pki_intermediate_ca_signed_by_root}`**

---

## Why Two Tiers

If you only have a root CA in Vault and the Vault server is compromised, an attacker has the root CA key and can issue arbitrary trusted certificates forever. With a two-tier CA, the root CA can be kept offline (or its Vault path locked down). Compromising the intermediate CA is bad, but you can revoke the intermediate CA certificate from the root and issue a new one — existing root trust anchors in clients continue to work for un-compromised certificates.
