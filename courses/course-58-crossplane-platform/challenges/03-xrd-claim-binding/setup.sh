#!/usr/bin/env bash
# setup.sh — Challenge 03: XRD Claim Binding
# Ensures Crossplane + provider-kubernetes are ready, installs function-patch-and-transform.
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

echo "==> Installing function-patch-and-transform (idempotent)"
kubectl apply -f - <<'YAML'
apiVersion: pkg.crossplane.io/v1beta1
kind: Function
metadata:
  name: function-patch-and-transform
spec:
  package: xpkg.upbound.io/crossplane-contrib/function-patch-and-transform:v0.8.0
YAML

echo "==> Ensuring namespace $NS exists"
kubectl create namespace "$NS" --dry-run=client -o yaml | kubectl apply -f -

echo "==> Waiting for function-patch-and-transform to be healthy (up to 2m)"
for i in $(seq 1 24); do
  FN_HEALTHY=$(kubectl get function function-patch-and-transform \
    -o jsonpath='{.status.conditions[?(@.type=="Healthy")].status}' 2>/dev/null || true)
  if [ "$FN_HEALTHY" = "True" ]; then
    echo "   function-patch-and-transform is Healthy"
    break
  fi
  echo "   Waiting... ($((i*5))s)"
  sleep 5
done

echo ""
echo "Setup complete. Namespace '$NS' and function-patch-and-transform are ready."
echo ""
echo "Your tasks:"
echo "  1. Create XRD 'xdojoapps.platform.dojo.io' with claim kind DojoApp"
echo "  2. Create a Composition targeting XDojoApp that provisions an Object (ConfigMap)"
echo "  3. Submit a DojoApp claim named 'my-app' in namespace '$NS'"
echo "  4. Run verify.sh when the claim shows Synced=True"
