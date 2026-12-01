#!/usr/bin/env bash
# setup.sh — Challenge 04: Composition patch-and-transform label propagation
# Ensures XRD xdojoapps.platform.dojo.io exists with spec.team field, function installed.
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

echo "==> Creating/updating XRD with spec.team field"
kubectl apply -f - <<'YAML'
apiVersion: apiextensions.crossplane.io/v1
kind: CompositeResourceDefinition
metadata:
  name: xdojoapps.platform.dojo.io
spec:
  group: platform.dojo.io
  names:
    kind: XDojoApp
    plural: xdojoapps
  claimNames:
    kind: DojoApp
    plural: dojoapps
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
              required: [appName]
              properties:
                appName:
                  type: string
                team:
                  type: string
                  default: default
YAML

echo "==> Waiting for XRD to be Established"
for i in $(seq 1 12); do
  ESTABLISHED=$(kubectl get xrd xdojoapps.platform.dojo.io \
    -o jsonpath='{.status.conditions[?(@.type=="Established")].status}' 2>/dev/null || true)
  if [ "$ESTABLISHED" = "True" ]; then
    echo "   XRD is Established"
    break
  fi
  echo "   Waiting... ($((i*5))s)"
  sleep 5
done

echo ""
echo "Setup complete."
echo ""
echo "Your tasks:"
echo "  1. Write a Composition for XDojoApp that creates TWO Object resources:"
echo "       - ConfigMap named '<appName>-primary' in dojo-crossplane"
echo "       - ConfigMap named '<appName>-secondary' in dojo-crossplane"
echo "  2. Each ConfigMap manifest must have label dojo/team patched from spec.team"
echo "  3. Submit claim: DojoApp/labeled-app in dojo-crossplane with spec.team: platform"
echo "  4. Run verify.sh"
