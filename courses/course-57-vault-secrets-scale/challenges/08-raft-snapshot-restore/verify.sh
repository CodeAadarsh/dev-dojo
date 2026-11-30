#!/usr/bin/env bash
set -uo pipefail

NAMESPACE="dojo-vault"
fail() { echo "FAIL: $1" >&2; exit 1; }

echo "==> Verifying: Raft Snapshot and Restore (challenge 08)"

kubectl get namespace "$NAMESPACE" >/dev/null 2>&1 \
  || fail "Namespace $NAMESPACE not found — run setup.sh first"

PRIMARY_POD=$(kubectl get pod -n "$NAMESPACE" -l app=vault-primary \
  -o jsonpath='{.items[0].metadata.name}' 2>/dev/null)
[ -n "$PRIMARY_POD" ] || fail "vault-primary pod not found — run setup.sh"

echo "    Primary pod: $PRIMARY_POD"

RESTORE_POD=$(kubectl get pod -n "$NAMESPACE" -l app=vault-restore \
  -o jsonpath='{.items[0].metadata.name}' 2>/dev/null || true)
[ -n "$RESTORE_POD" ] \
  || fail "No pod with label app=vault-restore found — deploy vault-restore and restore the snapshot"

RESTORE_PHASE=$(kubectl get pod "$RESTORE_POD" -n "$NAMESPACE" \
  -o jsonpath='{.status.phase}' 2>/dev/null)
[ "$RESTORE_PHASE" = "Running" ] \
  || fail "vault-restore pod is not Running (phase=$RESTORE_PHASE)"

echo "    Restore pod: $RESTORE_POD ($RESTORE_PHASE)"

# Check vault-restore can serve the challenge flag (from restored snapshot)
RESTORE_FLAG=$(kubectl exec -n "$NAMESPACE" "$RESTORE_POD" -- \
  sh -c 'VAULT_ADDR=http://127.0.0.1:8200 VAULT_TOKEN=root vault kv get -field=flag secret/dojo/challenge-08 2>/dev/null' \
  || true)
[ -n "$RESTORE_FLAG" ] \
  || fail "vault-restore cannot read secret/dojo/challenge-08 — snapshot may not be restored, or restore failed"

echo "    [OK] vault-restore serves secret/dojo/challenge-08"

# Check the restore-test secrets also exist
RESTORE_PASS=$(kubectl exec -n "$NAMESPACE" "$RESTORE_POD" -- \
  sh -c 'VAULT_ADDR=http://127.0.0.1:8200 VAULT_TOKEN=root vault kv get -field=password secret/restore-test/database 2>/dev/null' \
  || true)
[ "$RESTORE_PASS" = "restored-successfully" ] \
  || fail "secret/restore-test/database password='$RESTORE_PASS', expected 'restored-successfully' — check snapshot restore"

echo "    [OK] vault-restore serves secret/restore-test/database"

# Confirm primary still serves the same secrets (snapshot didn't break primary)
PRIMARY_FLAG=$(kubectl exec -n "$NAMESPACE" "$PRIMARY_POD" -- \
  sh -c 'VAULT_ADDR=http://127.0.0.1:8200 VAULT_TOKEN=root vault kv get -field=flag secret/dojo/challenge-08 2>/dev/null' \
  || true)
[ -n "$PRIMARY_FLAG" ] \
  || fail "vault-primary can no longer read secret/dojo/challenge-08 — snapshot operation should not affect primary"

echo "    [OK] vault-primary still intact"

echo ""
echo "$RESTORE_FLAG"
