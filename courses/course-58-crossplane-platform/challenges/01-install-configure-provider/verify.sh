#!/usr/bin/env bash
# verify.sh — Challenge 01: Install provider-kubernetes and configure ProviderConfig
set -uo pipefail

FLAG='KUBE{provider_kubernetes_configured}'

fail() { echo "FAIL: $1" >&2; exit 1; }

# Check Crossplane is running
kubectl -n crossplane-system get deployment crossplane >/dev/null 2>&1 \
  || fail "Crossplane deployment not found in crossplane-system — run setup.sh first"

# Check provider-kubernetes exists
kubectl get provider provider-kubernetes >/dev/null 2>&1 \
  || fail "Provider 'provider-kubernetes' not found — apply the Provider manifest first"

# Check provider is installed
INSTALLED=$(kubectl get provider provider-kubernetes \
  -o jsonpath='{.status.conditions[?(@.type=="Installed")].status}' 2>/dev/null)
[ "$INSTALLED" = "True" ] \
  || fail "Provider 'provider-kubernetes' is not Installed yet (Installed=${INSTALLED:-Unknown}) — wait for the package to pull"

# Check provider is healthy
HEALTHY=$(kubectl get provider provider-kubernetes \
  -o jsonpath='{.status.conditions[?(@.type=="Healthy")].status}' 2>/dev/null)
[ "$HEALTHY" = "True" ] \
  || fail "Provider 'provider-kubernetes' is not Healthy (Healthy=${HEALTHY:-Unknown}) — check provider pod logs in crossplane-system"

# Check ProviderConfig exists
kubectl get providerconfig.kubernetes.crossplane.io in-cluster >/dev/null 2>&1 \
  || fail "ProviderConfig 'in-cluster' not found — apply the ProviderConfig manifest with credentials.source: InjectedIdentity"

# Check ProviderConfig credential source
CRED_SOURCE=$(kubectl get providerconfig.kubernetes.crossplane.io in-cluster \
  -o jsonpath='{.spec.credentials.source}' 2>/dev/null)
[ "$CRED_SOURCE" = "InjectedIdentity" ] \
  || fail "ProviderConfig 'in-cluster' must have spec.credentials.source=InjectedIdentity (found: '${CRED_SOURCE:-unset}')"

echo "OK provider-kubernetes: Installed=True, Healthy=True"
echo "OK ProviderConfig 'in-cluster': credentials.source=InjectedIdentity"
echo ""
echo "All checks passed. Submit this flag in the platform:"
echo ""
echo "    $FLAG"
