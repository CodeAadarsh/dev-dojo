#!/usr/bin/env bash
set -uo pipefail

NAMESPACE="dojo-cilium"

fail() { echo "FAIL: $1" >&2; exit 1; }

echo "==> Verifying: Hubble Flow Analysis"

# Check the ConfigMap exists
kubectl get configmap flow-analysis -n "$NAMESPACE" > /dev/null 2>&1 \
  || fail "ConfigMap 'flow-analysis' not found in namespace '$NAMESPACE' — create it with your findings"

# Get the values
DROPPED_SOURCE=$(kubectl get configmap flow-analysis -n "$NAMESPACE" \
  -o jsonpath='{.data.dropped-source}')
DROPPED_DEST=$(kubectl get configmap flow-analysis -n "$NAMESPACE" \
  -o jsonpath='{.data.dropped-destination}')

[ -n "$DROPPED_SOURCE" ] \
  || fail "ConfigMap 'flow-analysis' is missing key 'dropped-source'"
[ -n "$DROPPED_DEST" ] \
  || fail "ConfigMap 'flow-analysis' is missing key 'dropped-destination'"

# Validate the source is the sender pod
[ "$DROPPED_SOURCE" = "hubble-sender" ] \
  || fail "dropped-source should be 'hubble-sender', got: '$DROPPED_SOURCE'. Check 'hubble observe --verdict DROPPED --namespace dojo-cilium'"

# Validate the destination is the receiver pod
[ "$DROPPED_DEST" = "hubble-receiver" ] \
  || fail "dropped-destination should be 'hubble-receiver', got: '$DROPPED_DEST'. The dropped flows go from sender to receiver."

echo ""
echo "==> Flow analysis verified."
echo "    Source:      $DROPPED_SOURCE"
echo "    Destination: $DROPPED_DEST"
echo "    Drop reason: POLICY_DENIED (CiliumNetworkPolicy has no matching ingress rule for 'app=hubble-sender')"
echo ""
echo "KUBE{hubble_reveals_the_dropped_flow}"
