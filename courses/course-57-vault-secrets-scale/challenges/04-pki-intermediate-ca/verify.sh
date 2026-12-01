#!/usr/bin/env bash
set -uo pipefail

NAMESPACE="dojo-vault"
fail() { echo "FAIL: $1" >&2; exit 1; }

echo "==> Verifying: PKI Intermediate CA (challenge 04)"

kubectl get namespace "$NAMESPACE" >/dev/null 2>&1 \
  || fail "Namespace $NAMESPACE not found — run setup.sh first"

VAULT_POD=$(kubectl get pod -n "$NAMESPACE" -l app=vault \
  -o jsonpath='{.items[0].metadata.name}' 2>/dev/null)
[ -n "$VAULT_POD" ] || fail "Vault pod not found in $NAMESPACE"

VAULT_PHASE=$(kubectl get pod "$VAULT_POD" -n "$NAMESPACE" \
  -o jsonpath='{.status.phase}' 2>/dev/null)
[ "$VAULT_PHASE" = "Running" ] || fail "Vault pod is not Running"

echo "    Vault pod: $VAULT_POD"

# Check pki_int secrets engine is enabled
PKI_INT=$(kubectl exec -n "$NAMESPACE" "$VAULT_POD" -- \
  sh -c 'VAULT_ADDR=http://127.0.0.1:8200 VAULT_TOKEN=root vault secrets list -format=table 2>/dev/null' \
  | grep -c "^pki_int/" || true)
[ "$PKI_INT" -gt 0 ] \
  || fail "pki_int secrets engine not enabled — run: vault secrets enable -path=pki_int pki"

echo "    [OK] pki_int secrets engine enabled"

# Check the intermediate CA is configured by reading the CA cert
INT_CA=$(kubectl exec -n "$NAMESPACE" "$VAULT_POD" -- \
  sh -c 'VAULT_ADDR=http://127.0.0.1:8200 VAULT_TOKEN=root vault read -field=certificate pki_int/cert/ca 2>/dev/null' \
  || true)
[ -n "$INT_CA" ] \
  || fail "pki_int has no CA certificate — complete the intermediate CA setup (generate CSR, sign with root, import)"

echo "    [OK] pki_int CA certificate is set"

# Check the CA cert mentions Intermediate in its subject
INT_CN=$(kubectl exec -n "$NAMESPACE" "$VAULT_POD" -- \
  sh -c 'VAULT_ADDR=http://127.0.0.1:8200 VAULT_TOKEN=root vault read -field=certificate pki_int/cert/ca 2>/dev/null | openssl x509 -noout -subject 2>/dev/null' \
  || true)
echo "$INT_CN" | grep -qi "Intermediate" \
  || fail "Intermediate CA subject does not contain 'Intermediate' (got: $INT_CN) — use CN='Dojo Intermediate CA'"

echo "    [OK] intermediate CA CN: $INT_CN"

# Check the CA chain contains the Root CA
CA_CHAIN=$(kubectl exec -n "$NAMESPACE" "$VAULT_POD" -- \
  sh -c 'VAULT_ADDR=http://127.0.0.1:8200 VAULT_TOKEN=root vault read -field=ca_chain pki_int/cert/ca 2>/dev/null' \
  || true)
echo "$CA_CHAIN" | grep -qi "Root CA" 2>/dev/null || \
  # fallback: check issuing_ca from the pki/cert/ca
  kubectl exec -n "$NAMESPACE" "$VAULT_POD" -- \
    sh -c 'VAULT_ADDR=http://127.0.0.1:8200 VAULT_TOKEN=root vault read -field=certificate pki/cert/ca 2>/dev/null | openssl x509 -noout -subject 2>/dev/null' \
  | grep -qi "Root CA" \
  || fail "Root CA not found — make sure pki/root/generate/internal used CN='Dojo Root CA'"

echo "    [OK] root CA present in chain"

# Check the dojo-services role exists
ROLE_CHECK=$(kubectl exec -n "$NAMESPACE" "$VAULT_POD" -- \
  sh -c 'VAULT_ADDR=http://127.0.0.1:8200 VAULT_TOKEN=root vault read pki_int/roles/dojo-services 2>/dev/null' \
  | grep -c "allowed_domains" || true)
[ "$ROLE_CHECK" -gt 0 ] \
  || fail "pki_int/roles/dojo-services not found — create the role"

echo "    [OK] pki_int/roles/dojo-services exists"

# Issue a test cert to prove the chain works
ISSUED=$(kubectl exec -n "$NAMESPACE" "$VAULT_POD" -- \
  sh -c 'VAULT_ADDR=http://127.0.0.1:8200 VAULT_TOKEN=root vault write -format=table pki_int/issue/dojo-services common_name=api.dojo-vault.svc.cluster.local ttl=1h 2>/dev/null' \
  | grep -c "^certificate" || true)
[ "$ISSUED" -gt 0 ] \
  || fail "Failed to issue cert from pki_int/issue/dojo-services — check role configuration"

echo "    [OK] leaf certificate issued successfully from pki_int"

FLAG=$(kubectl exec -n "$NAMESPACE" "$VAULT_POD" -- \
  sh -c 'VAULT_ADDR=http://127.0.0.1:8200 VAULT_TOKEN=root vault kv get -field=flag secret/dojo/challenge-04 2>/dev/null' \
  || true)
[ -n "$FLAG" ] || fail "Flag secret not found — run setup.sh"

echo ""
echo "$FLAG"
