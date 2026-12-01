#!/usr/bin/env bash
set -uo pipefail

fail() { echo "FAIL: $1" >&2; exit 1; }

echo "==> Verifying: Cluster Mesh Global Service"

# Check local service annotation
LOCAL_GLOBAL=$(kubectl get service mesh-backend -n dojo-mesh-local \
  -o jsonpath='{.metadata.annotations.service\.cilium\.io/global}' 2>/dev/null || echo "")
[ "$LOCAL_GLOBAL" = "true" ] \
  || fail "Service 'mesh-backend' in 'dojo-mesh-local' missing annotation service.cilium.io/global=true (got: '$LOCAL_GLOBAL'). Annotate it: kubectl annotate svc mesh-backend -n dojo-mesh-local service.cilium.io/global=true"

LOCAL_SHARED=$(kubectl get service mesh-backend -n dojo-mesh-local \
  -o jsonpath='{.metadata.annotations.service\.cilium\.io/shared}' 2>/dev/null || echo "")
[ "$LOCAL_SHARED" = "true" ] \
  || fail "Service 'mesh-backend' in 'dojo-mesh-local' missing annotation service.cilium.io/shared=true (got: '$LOCAL_SHARED'). Add it: kubectl annotate svc mesh-backend -n dojo-mesh-local service.cilium.io/shared=true"

# Check remote service annotation
REMOTE_GLOBAL=$(kubectl get service mesh-backend -n dojo-mesh-remote \
  -o jsonpath='{.metadata.annotations.service\.cilium\.io/global}' 2>/dev/null || echo "")
[ "$REMOTE_GLOBAL" = "true" ] \
  || fail "Service 'mesh-backend' in 'dojo-mesh-remote' missing annotation service.cilium.io/global=true (got: '$REMOTE_GLOBAL')"

REMOTE_SHARED=$(kubectl get service mesh-backend -n dojo-mesh-remote \
  -o jsonpath='{.metadata.annotations.service\.cilium\.io/shared}' 2>/dev/null || echo "")
[ "$REMOTE_SHARED" = "true" ] \
  || fail "Service 'mesh-backend' in 'dojo-mesh-remote' missing annotation service.cilium.io/shared=true (got: '$REMOTE_SHARED')"

# Count EndpointSlices for local service
LOCAL_EP_COUNT=$(kubectl get endpointslice -n dojo-mesh-local \
  -l kubernetes.io/service-name=mesh-backend \
  -o jsonpath='{.items}' | tr -cd '{' | wc -c | tr -d ' ')
[ "$LOCAL_EP_COUNT" -ge 1 ] \
  || fail "No EndpointSlices found for mesh-backend in dojo-mesh-local — wait for pods to become ready"

# Count EndpointSlices for remote service
REMOTE_EP_COUNT=$(kubectl get endpointslice -n dojo-mesh-remote \
  -l kubernetes.io/service-name=mesh-backend \
  -o jsonpath='{.items}' | tr -cd '{' | wc -c | tr -d ' ')
[ "$REMOTE_EP_COUNT" -ge 1 ] \
  || fail "No EndpointSlices found for mesh-backend in dojo-mesh-remote — wait for pods to become ready"

echo ""
echo "==> Global service annotations verified."
echo "    dojo-mesh-local/mesh-backend:  global=true, shared=true, endpoint slices=$LOCAL_EP_COUNT"
echo "    dojo-mesh-remote/mesh-backend: global=true, shared=true, endpoint slices=$REMOTE_EP_COUNT"
echo ""
echo "    In a real Cluster Mesh, Cilium would merge these backends into one LB pool."
echo "    With affinity=local, traffic prefers dojo-mesh-local backends and fails over to dojo-mesh-remote."
echo ""
echo "KUBE{global_service_spans_mesh_clusters}"
