#!/usr/bin/env bash
set -uo pipefail

NAMESPACE="dojo-vault"
TARGET_B64="dmF1bHQtZG9qby1zZWNyZXQtcGF5bG9hZA=="
fail() { echo "FAIL: $1" >&2; exit 1; }

echo "==> Verifying: Transit Encryption (challenge 06)"

kubectl get namespace "$NAMESPACE" >/dev/null 2>&1 \
  || fail "Namespace $NAMESPACE not found — run setup.sh first"

VAULT_POD=$(kubectl get pod -n "$NAMESPACE" -l app=vault \
  -o jsonpath='{.items[0].metadata.name}' 2>/dev/null)
[ -n "$VAULT_POD" ] || fail "Vault pod not found in $NAMESPACE"

VAULT_PHASE=$(kubectl get pod "$VAULT_POD" -n "$NAMESPACE" \
  -o jsonpath='{.status.phase}' 2>/dev/null)
[ "$VAULT_PHASE" = "Running" ] || fail "Vault pod is not Running"

echo "    Vault pod: $VAULT_POD"

# Check transit engine enabled
TRANSIT=$(kubectl exec -n "$NAMESPACE" "$VAULT_POD" -- \
  sh -c 'VAULT_ADDR=http://127.0.0.1:8200 VAULT_TOKEN=root vault secrets list -format=table 2>/dev/null' \
  | grep -c "^transit/" || true)
[ "$TRANSIT" -gt 0 ] \
  || fail "transit secrets engine not enabled — run: vault secrets enable transit"

echo "    [OK] transit secrets engine enabled"

# Check customer-data key exists and has been rotated (latest_version >= 2)
LATEST_VER=$(kubectl exec -n "$NAMESPACE" "$VAULT_POD" -- \
  sh -c 'VAULT_ADDR=http://127.0.0.1:8200 VAULT_TOKEN=root vault read -field=latest_version transit/keys/customer-data 2>/dev/null' \
  || true)
[ -n "$LATEST_VER" ] \
  || fail "transit/keys/customer-data not found — create it with: vault write -f transit/keys/customer-data"
[ "$LATEST_VER" -ge 2 ] \
  || fail "customer-data key latest_version=$LATEST_VER, expected >= 2 — rotate it: vault write -f transit/keys/customer-data/rotate"

echo "    [OK] customer-data key latest_version: $LATEST_VER"

# Encrypt the target plaintext and decrypt it back
CIPHER=$(kubectl exec -n "$NAMESPACE" "$VAULT_POD" -- \
  sh -c "VAULT_ADDR=http://127.0.0.1:8200 VAULT_TOKEN=root vault write -field=ciphertext transit/encrypt/customer-data plaintext=$TARGET_B64 2>/dev/null" \
  || true)
[ -n "$CIPHER" ] \
  || fail "Failed to encrypt with transit/encrypt/customer-data"

echo "    [OK] encryption succeeded: ${CIPHER:0:20}..."

DECRYPTED=$(kubectl exec -n "$NAMESPACE" "$VAULT_POD" -- \
  sh -c "VAULT_ADDR=http://127.0.0.1:8200 VAULT_TOKEN=root vault write -field=plaintext transit/decrypt/customer-data ciphertext='$CIPHER' 2>/dev/null" \
  || true)
[ "$DECRYPTED" = "$TARGET_B64" ] \
  || fail "Decrypted value does not match original base64 (got: '$DECRYPTED')"

echo "    [OK] decrypt roundtrip verified"

# Check that a v2 ciphertext exists by rewrapping
V2_CIPHER=$(kubectl exec -n "$NAMESPACE" "$VAULT_POD" -- \
  sh -c "VAULT_ADDR=http://127.0.0.1:8200 VAULT_TOKEN=root vault write -field=ciphertext transit/rewrap/customer-data ciphertext='$CIPHER' 2>/dev/null" \
  || true)
echo "$V2_CIPHER" | grep -q "^vault:v2:" \
  || fail "Rewrapped ciphertext does not start with vault:v2: (got: '$V2_CIPHER') — ensure key was rotated before rewrapping"

echo "    [OK] rewrapped ciphertext: ${V2_CIPHER:0:20}..."

FLAG=$(kubectl exec -n "$NAMESPACE" "$VAULT_POD" -- \
  sh -c 'VAULT_ADDR=http://127.0.0.1:8200 VAULT_TOKEN=root vault kv get -field=flag secret/dojo/challenge-06 2>/dev/null' \
  || true)
[ -n "$FLAG" ] || fail "Flag secret not found — run setup.sh"

echo ""
echo "$FLAG"
