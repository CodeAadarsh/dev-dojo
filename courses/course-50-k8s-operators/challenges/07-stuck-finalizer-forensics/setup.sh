#!/usr/bin/env bash
# setup.sh for 07-stuck-finalizer-forensics
# Plants a namespace stuck in Terminating due to a Website with a bad finalizer.
# The flag is hidden in a Secret in the namespace.
set -euo pipefail

NS="dojo-forensics"

ctx=$(kubectl config current-context 2>/dev/null || echo "none")
if [ "$ctx" != "kind-dojo" ]; then
  echo "WARNING: current context is '$ctx', expected 'kind-dojo'."
  echo "         This challenge requires the kind-dojo cluster."
  echo "         Run: kubectl config use-context kind-dojo"
  exit 1
fi

echo "Setting up stuck-finalizer scenario in namespace: $NS"

# Apply the Website CRD if not already present
# Check if the CRD exists first
if ! kubectl get crd websites.dojo.io >/dev/null 2>&1; then
  echo "Applying Website CRD..."
  kubectl apply -f - << 'CRD_EOF'
apiVersion: apiextensions.k8s.io/v1
kind: CustomResourceDefinition
metadata:
  name: websites.dojo.io
spec:
  group: dojo.io
  names:
    kind: Website
    listKind: WebsiteList
    plural: websites
    singular: website
  scope: Namespaced
  versions:
    - name: v1
      served: true
      storage: true
      schema:
        openAPIV3Schema:
          type: object
          properties:
            spec:
              type: object
              properties:
                replicas:
                  type: integer
                url:
                  type: string
            status:
              type: object
CRD_EOF
fi

# Create namespace (idempotent — may already be in Terminating)
if ! kubectl get namespace "$NS" >/dev/null 2>&1; then
  kubectl create namespace "$NS"
fi

# Create a Website with a bad finalizer (the controller for this finalizer doesn't exist)
kubectl apply -f - <<EOF
apiVersion: dojo.io/v1
kind: Website
metadata:
  name: stuck-website
  namespace: $NS
  finalizers:
    - dojo.io/nonexistent-controller-cleanup
spec:
  replicas: 1
  url: https://example.com
EOF

# Plant the flag in a Secret in the namespace
# Flag: KUBE{patch_metadata_finalizers_to_unblock}
kubectl apply -f - <<EOF
apiVersion: v1
kind: Secret
metadata:
  name: forensics-flag
  namespace: $NS
  annotations:
    hint: "The finalizer string on the stuck Website is the key. The unblock command patches metadata.finalizers to []."
type: Opaque
stringData:
  flag: "KUBE{patch_metadata_finalizers_to_unblock}"
  finalizer: "dojo.io/nonexistent-controller-cleanup"
  unblock-cmd: "kubectl patch website stuck-website -n dojo-forensics -p '{\"metadata\":{\"finalizers\":[]}}' --type=merge"
EOF

echo ""
echo "Scenario planted."
echo ""
echo "Now triggering deletion of the namespace to create the stuck state..."
# Delete the namespace — it will get stuck because the Website has a finalizer
# and there's no controller to remove it
kubectl delete namespace "$NS" --wait=false 2>/dev/null || true

echo ""
echo "Namespace $NS is now being deleted (or already Terminating)."
echo "The Website 'stuck-website' has a finalizer with no corresponding controller."
echo ""
echo "Your mission: find the flag in the cluster."
echo ""
echo "Starting points:"
echo "  kubectl get namespace $NS -o jsonpath='{.status.phase}'"
echo "  kubectl get websites -n $NS -o yaml"
echo "  kubectl get secrets -n $NS"
echo ""
echo "The flag is accessible from cluster state. Find it without force-patching first."
echo "(Or patch the finalizer to unblock and read the events/annotations)."
