#!/usr/bin/env bash
# setup.sh — Challenge 01: Install provider-kubernetes and configure ProviderConfig
# Installs Crossplane v1.16.0 via Helm into crossplane-system.
# The learner must then install provider-kubernetes and create the ProviderConfig.
set -euo pipefail

NS=crossplane-system
CROSSPLANE_VERSION=1.16.0

if ! kubectl config current-context 2>/dev/null | grep -q kind-dojo; then
  echo "WARNING: current kube-context is not 'kind-dojo'. Targeting current context anyway."
fi

echo "==> Ensuring namespace $NS exists"
kubectl create namespace "$NS" --dry-run=client -o yaml | kubectl apply -f -

echo "==> Adding Crossplane Helm repo"
helm repo add crossplane-stable https://charts.crossplane.io/stable 2>/dev/null || true
helm repo update crossplane-stable

echo "==> Installing Crossplane $CROSSPLANE_VERSION (idempotent)"
helm upgrade --install crossplane crossplane-stable/crossplane \
  --namespace "$NS" \
  --version "$CROSSPLANE_VERSION" \
  --set args='{--enable-composition-functions}' \
  --wait \
  --timeout 5m

echo "==> Waiting for Crossplane pods to be ready"
kubectl -n "$NS" rollout status deployment/crossplane --timeout=120s
kubectl -n "$NS" rollout status deployment/crossplane-rbac-manager --timeout=120s

echo ""
echo "Crossplane $CROSSPLANE_VERSION is running in namespace '$NS'."
echo ""
echo "Your tasks:"
echo "  1. Create a Provider named 'provider-kubernetes' using package:"
echo "       xpkg.upbound.io/crossplane-contrib/provider-kubernetes:v0.14.1"
echo "  2. Create a DeploymentRuntimeConfig + ClusterRoleBinding so the provider SA"
echo "       has permission to manage cluster resources."
echo "  3. Create a ProviderConfig named 'in-cluster' with credentials.source: InjectedIdentity"
echo "  4. Wait until the Provider is INSTALLED=True HEALTHY=True."
echo "  5. Run verify.sh to claim your flag."
