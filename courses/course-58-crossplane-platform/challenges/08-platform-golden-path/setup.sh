#!/usr/bin/env bash
# setup.sh — Challenge 08: Golden Path Database XRD
# Ensures Crossplane + provider-kubernetes + function-patch-and-transform are ready.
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
echo "Setup complete. All prerequisites are ready."
echo ""
echo "Your tasks (everything from scratch):"
echo "  1. Create XRD 'xdatabases.platform.dojo.io' (claim kind: Database)"
echo "       connectionSecretKeys: host, port, username"
echo "       fields: spec.engine (string, default postgres), spec.storageGB (integer, default 10)"
echo "  2. Create a Composition that provisions 3 Objects in dojo-crossplane:"
echo "       - <claim>-db-config (ConfigMap)"
echo "       - <claim>-db-credentials (Secret with username/password)"
echo "       - <claim>-db-status (ConfigMap with provisioned=true)"
echo "  3. Expose connection details: host, port, username"
echo "  4. Submit claim Database/my-golden-db in $NS with:"
echo "       spec.engine=postgres, spec.storageGB=20"
echo "       spec.writeConnectionSecretToRef.name=my-golden-db-conn"
echo "  5. Run verify.sh"
