#!/usr/bin/env bash
# setup.sh — Challenge 05: Connection details Secret
# Creates DojoDB XRD with connectionSecretKeys and installs function-patch-and-transform.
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

echo "==> Creating DojoDB XRD with connectionSecretKeys"
kubectl apply -f - <<'YAML'
apiVersion: apiextensions.crossplane.io/v1
kind: CompositeResourceDefinition
metadata:
  name: xdojodbs.platform.dojo.io
spec:
  group: platform.dojo.io
  names:
    kind: XDojoDB
    plural: xdojodbs
  claimNames:
    kind: DojoDB
    plural: dojodbs
  connectionSecretKeys:
    - endpoint
  versions:
    - name: v1alpha1
      served: true
      referenceable: true
      schema:
        openAPIV3Schema:
          type: object
          properties:
            spec:
              type: object
              properties: {}
YAML

echo "==> Waiting for DojoDB XRD to be Established"
for i in $(seq 1 12); do
  ESTABLISHED=$(kubectl get xrd xdojodbs.platform.dojo.io \
    -o jsonpath='{.status.conditions[?(@.type=="Established")].status}' 2>/dev/null || true)
  if [ "$ESTABLISHED" = "True" ]; then
    echo "   XRD is Established"
    break
  fi
  echo "   Waiting... ($((i*5))s)"
  sleep 5
done

echo ""
echo "Setup complete. DojoDB XRD is ready."
echo ""
echo "Your tasks:"
echo "  1. Write a Composition for XDojoDB that creates one Object"
echo "  2. The composed resource must have a connectionDetails entry of type FromValue:"
echo "       name: endpoint"
echo "       value: postgres.dojo-crossplane.svc.cluster.local:5432"
echo "  3. Submit claim DojoDB/my-db in $NS with writeConnectionSecretToRef.name=my-db-conn"
echo "  4. Run verify.sh when the Secret appears"
