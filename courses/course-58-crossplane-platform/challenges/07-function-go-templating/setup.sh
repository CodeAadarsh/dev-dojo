#!/usr/bin/env bash
# setup.sh — Challenge 07: function-go-templating conditional resource
# Installs function-go-templating, updates XRD to include spec.enableDebug.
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

echo "==> Installing function-go-templating (idempotent)"
kubectl apply -f - <<'YAML'
apiVersion: pkg.crossplane.io/v1beta1
kind: Function
metadata:
  name: function-go-templating
spec:
  package: xpkg.upbound.io/crossplane-contrib/function-go-templating:v0.7.0
YAML

echo "==> Ensuring namespace $NS exists"
kubectl create namespace "$NS" --dry-run=client -o yaml | kubectl apply -f -

echo "==> Updating XRD to include spec.enableDebug"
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
              properties:
                appName:
                  type: string
                  default: default
                team:
                  type: string
                  default: default
                enableDebug:
                  type: boolean
                  default: false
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

echo "==> Waiting for function-go-templating to be healthy (up to 2m)"
for i in $(seq 1 24); do
  FN_HEALTHY=$(kubectl get function function-go-templating \
    -o jsonpath='{.status.conditions[?(@.type=="Healthy")].status}' 2>/dev/null || true)
  if [ "$FN_HEALTHY" = "True" ]; then
    echo "   function-go-templating is Healthy"
    break
  fi
  echo "   Waiting... ($((i*5))s)"
  sleep 5
done

echo ""
echo "Setup complete. function-go-templating is running."
echo "XRD xdojoapps.platform.dojo.io now has spec.enableDebug field."
echo ""
echo "Your tasks:"
echo "  1. Create a Composition for XDojoApp using function-go-templating"
echo "  2. The template must conditionally create a ConfigMap named"
echo "       'debug-config-<XR-name>' only when spec.enableDebug=true"
echo "  3. Submit claim DojoApp/debug-enabled-app in $NS with spec.enableDebug=true"
echo "  4. Run verify.sh when the ConfigMap appears"
