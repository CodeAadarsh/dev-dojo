#!/usr/bin/env bash
# setup.sh — Challenge 02: Object managed resource observing a ConfigMap
# Ensures Crossplane + provider-kubernetes are ready, creates dojo-crossplane namespace.
set -euo pipefail

NS=dojo-crossplane

if ! kubectl config current-context 2>/dev/null | grep -q kind-dojo; then
  echo "WARNING: current kube-context is not 'kind-dojo'. Targeting current context anyway."
fi

echo "==> Checking Crossplane is running"
kubectl -n crossplane-system get deployment crossplane >/dev/null 2>&1 \
  || { echo "ERROR: Crossplane not found. Complete challenge-01 first."; exit 1; }

echo "==> Checking provider-kubernetes is healthy"
HEALTHY=$(kubectl get provider provider-kubernetes \
  -o jsonpath='{.status.conditions[?(@.type=="Healthy")].status}' 2>/dev/null || true)
if [ "$HEALTHY" != "True" ]; then
  echo "ERROR: provider-kubernetes is not Healthy. Complete challenge-01 first."
  exit 1
fi

echo "==> Ensuring namespace $NS exists"
kubectl create namespace "$NS" --dry-run=client -o yaml | kubectl apply -f -

echo ""
echo "Namespace '$NS' is ready."
echo ""
echo "Your task:"
echo "  Create an Object named 'dojo-app-config' (kubernetes.crossplane.io/v1alpha2)"
echo "  that manages a ConfigMap named 'dojo-app-config' in namespace '$NS'"
echo "  with data key APP_ENV=production."
echo "  Then run verify.sh."
