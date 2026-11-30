# Challenge 06: Transit Encryption — Solution

## Setup

```bash
VAULT_POD=$(kubectl get pod -n dojo-vault -l app=vault -o jsonpath='{.items[0].metadata.name}')
kubectl exec -n dojo-vault "$VAULT_POD" -- sh
export VAULT_ADDR=http://127.0.0.1:8200
export VAULT_TOKEN=root
```

## Step 1: Enable Transit Engine

```bash
vault secrets enable transit
# Success! Enabled the transit secrets engine at: transit/
```

## Step 2: Create the Key

```bash
vault write -f transit/keys/customer-data
# Success! Data written to: transit/keys/customer-data
# Default type: aes256-gcm96

# Inspect the key
vault read transit/keys/customer-data
# latest_version:    1
# type:              aes256-gcm96
```

## Step 3: Encrypt

The transit engine requires base64-encoded plaintext:

```bash
PLAINTEXT=$(printf '%s' 'vault-dojo-secret-payload' | base64)
echo "$PLAINTEXT"
# dmF1bHQtZG9qby1zZWNyZXQtcGF5bG9hZA==

CIPHER=$(vault write -field=ciphertext transit/encrypt/customer-data \
  plaintext="$PLAINTEXT")
echo "$CIPHER"
# vault:v1:abc123XYZ...
```

## Step 4: Decrypt and Verify

```bash
DECRYPTED=$(vault write -field=plaintext transit/decrypt/customer-data \
  ciphertext="$CIPHER")
echo "$DECRYPTED"
# dmF1bHQtZG9qby1zZWNyZXQtcGF5bG9hZA==  (base64 of original)

echo "$DECRYPTED" | base64 -d
# vault-dojo-secret-payload
```

## Step 5: Rotate the Key

```bash
vault write -f transit/keys/customer-data/rotate
# Success! — latest_version is now 2

vault read -field=latest_version transit/keys/customer-data
# 2
```

## Step 6: Rewrap Old Ciphertext

Old ciphertext (`vault:v1:...`) still decrypts correctly — Vault keeps old key versions. Rewrap upgrades it to the new version:

```bash
V2_CIPHER=$(vault write -field=ciphertext transit/rewrap/customer-data \
  ciphertext="$CIPHER")
echo "$V2_CIPHER"
# vault:v2:xyz789ABC...  ← encrypted with key version 2 now
```

## Step 7: Get the Flag

```bash
vault kv get -field=flag secret/dojo/challenge-06
# KUBE{transit_encrypt_decrypt_roundtrip}
```

**Flag: `KUBE{transit_encrypt_decrypt_roundtrip}`**

---

## Transit Use Cases

- **Database column encryption:** App encrypts PII before writing to DB; DB only stores `vault:v1:...` values
- **Envelope encryption:** Encrypt a DEK (data encryption key) with Transit, store wrapped DEK alongside data
- **HMAC for auditing:** Deterministic HMAC lets you check if a value exists without storing the plaintext
- **Signing:** Use ECDSA keys for JWT signing without exposing the private key
