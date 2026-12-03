#!/usr/bin/env bash
set -uo pipefail

NAMESPACE="dojo-vault"
fail() { echo "FAIL: $1" >&2; exit 1; }

echo "==> Verifying: KV v2 Versioning (challenge 02)"

kubectl get namespace "$NAMESPACE" >/dev/null 2>&1 \
  || fail "Namespace $NAMESPACE not found — run setup.sh first"

VAULT_POD=$(kubectl get pod -n "$NAMESPACE" -l app=vault \
  -o jsonpath='{.items[0].metadata.name}' 2>/dev/null)
[ -n "$VAULT_POD" ] || fail "Vault pod not found in $NAMESPACE"

VAULT_PHASE=$(kubectl get pod "$VAULT_POD" -n "$NAMESPACE" \
  -o jsonpath='{.status.phase}' 2>/dev/null)
[ "$VAULT_PHASE" = "Running" ] \
  || fail "Vault pod is not Running (phase=$VAULT_PHASE)"

echo "    Vault pod: $VAULT_POD ($VAULT_PHASE)"

# Check current version >= 4 (3 initial + 1 rollback write)
CURRENT_VER=$(kubectl exec -n "$NAMESPACE" "$VAULT_POD" -- \
  sh -c 'VAULT_ADDR=http://127.0.0.1:8200 VAULT_TOKEN=root vault kv metadata get -format=table secret/app/api-config 2>/dev/null' \
  | grep "^current_version" | awk '{print $2}' || true)
[ -n "$CURRENT_VER" ] \
  || fail "secret/app/api-config metadata not found — write the secret first"
[ "$CURRENT_VER" -ge 4 ] \
  || fail "current_version is $CURRENT_VER, expected at least 4 (3 writes + 1 rollback)"

echo "    [OK] current_version: $CURRENT_VER"

# Check version 2 is soft-deleted (deletion_time is non-empty)
# Use -format=json: the -format=table header changed in Vault 1.16.x and no longer
# outputs a bare "Versions" line, so awk range matching against it always fails.
# With JSON output, field-split on '"' gives $4 as the deletion_time value when
# parsing the "2" version block; empty string means not deleted.
V2_DELETION=$(kubectl exec -n "$NAMESPACE" "$VAULT_POD" -- \
  sh -c 'VAULT_ADDR=http://127.0.0.1:8200 VAULT_TOKEN=root vault kv metadata get -format=json secret/app/api-config 2>/dev/null' \
  | awk -F'"' '/"2":/{f=1} f && /deletion_time/{print $4; f=0} /"[3-9]":/{f=0}' || true)
[ -n "$V2_DELETION" ] && [ "$V2_DELETION" != "n/a" ] \
  || fail "Version 2 does not appear to be soft-deleted — run: vault kv delete -versions=2 secret/app/api-config"

echo "    [OK] version 2 is soft-deleted (deletion_time: $V2_DELETION)"

# Check current version contains api_key=v1-stable
CURRENT_KEY=$(kubectl exec -n "$NAMESPACE" "$VAULT_POD" -- \
  sh -c 'VAULT_ADDR=http://127.0.0.1:8200 VAULT_TOKEN=root vault kv get -field=api_key secret/app/api-config 2>/dev/null' \
  || true)
[ "$CURRENT_KEY" = "v1-stable" ] \
  || fail "Current version api_key='$CURRENT_KEY', expected 'v1-stable' — rollback by re-writing with api_key=v1-stable"

echo "    [OK] current version api_key=v1-stable"

# Read and emit the flag
FLAG=$(kubectl exec -n "$NAMESPACE" "$VAULT_POD" -- \
  sh -c 'VAULT_ADDR=http://127.0.0.1:8200 VAULT_TOKEN=root vault kv get -field=flag secret/dojo/challenge-02 2>/dev/null' \
  || true)
[ -n "$FLAG" ] || fail "Flag secret not found — run setup.sh to seed it"

echo ""
echo "$FLAG"
