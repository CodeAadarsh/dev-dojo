#!/usr/bin/env bash
# setup.sh — Challenge 06: Composition revision upgrade
# Creates XRD, Composition revision 1, and a claim with compositionUpdatePolicy: Manual.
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

echo "==> Creating XRD (idempotent)"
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

echo "==> Creating Composition revision 1 (annotation dojo/version=v1)"
kubectl apply -f - <<'YAML'
apiVersion: apiextensions.crossplane.io/v1
kind: Composition
metadata:
  name: xdojoapps-revtest
  annotations:
    dojo/version: v1
spec:
  compositeTypeRef:
    apiVersion: platform.dojo.io/v1alpha1
    kind: XDojoApp
  mode: Pipeline
  pipeline:
    - step: patch-and-transform
      functionRef:
        name: function-patch-and-transform
      input:
        apiVersion: pt.fn.crossplane.io/v1beta1
        kind: Resources
        resources:
          - name: app-config
            base:
              apiVersion: kubernetes.crossplane.io/v1alpha2
              kind: Object
              spec:
                providerConfigRef:
                  name: in-cluster
                forProvider:
                  manifest:
                    apiVersion: v1
                    kind: ConfigMap
                    metadata:
                      name: revtest-app-config
                      namespace: dojo-crossplane
                    data:
                      version: v1
YAML

echo "==> Submitting DojoApp claim with compositionUpdatePolicy=Manual"
kubectl apply -f - <<'YAML'
apiVersion: platform.dojo.io/v1alpha1
kind: DojoApp
metadata:
  name: revision-test-app
  namespace: dojo-crossplane
spec:
  appName: revision-test
  compositionRef:
    name: xdojoapps-revtest
  compositionUpdatePolicy: Manual
YAML

echo "==> Waiting for claim to be Synced"
for i in $(seq 1 24); do
  SYNCED=$(kubectl -n "$NS" get dojoapps.platform.dojo.io revision-test-app \
    -o jsonpath='{.status.conditions[?(@.type=="Synced")].status}' 2>/dev/null || true)
  if [ "$SYNCED" = "True" ]; then
    echo "   Claim is Synced"
    break
  fi
  echo "   Waiting... ($((i*5))s)"
  sleep 5
done

echo ""
echo "Setup complete. Composition 'xdojoapps-revtest' is at revision 1."
echo "Claim 'revision-test-app' uses compositionUpdatePolicy=Manual."
echo ""
echo "Your tasks:"
echo "  1. Update Composition 'xdojoapps-revtest' to add annotation dojo/version=v2"
echo "       kubectl annotate composition xdojoapps-revtest dojo/version=v2 --overwrite"
echo "  2. Find the new CompositionRevision name"
echo "  3. Patch the XR to use the new revision via spec.compositionRevisionRef.name"
echo "  4. Run verify.sh"
