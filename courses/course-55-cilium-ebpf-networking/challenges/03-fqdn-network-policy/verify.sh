#!/usr/bin/env bash
set -uo pipefail

NAMESPACE="dojo-cilium"
POLICY_NAME="fqdn-allow-example"

fail() { echo "FAIL: $1" >&2; exit 1; }

echo "==> Verifying: FQDN-Based Egress Policy"

# Check the policy exists
kubectl get ciliumnetworkpolicy "$POLICY_NAME" -n "$NAMESPACE" > /dev/null 2>&1 \
  || fail "CiliumNetworkPolicy '$POLICY_NAME' not found in namespace '$NAMESPACE'"

# Check endpointSelector selects app=fqdn-client
ENDPOINT_LABEL=$(kubectl get ciliumnetworkpolicy "$POLICY_NAME" -n "$NAMESPACE" \
  -o jsonpath='{.spec.endpointSelector.matchLabels.app}')
[ "$ENDPOINT_LABEL" = "fqdn-client" ] \
  || fail "endpointSelector.matchLabels.app must be 'fqdn-client', got: '$ENDPOINT_LABEL'"

# Check toFQDNs exists in egress
FQDN_COUNT=$(kubectl get ciliumnetworkpolicy "$POLICY_NAME" -n "$NAMESPACE" \
  -o jsonpath='{.spec.egress[*].toFQDNs}' | tr -cd '{' | wc -c | tr -d ' ')
[ "$FQDN_COUNT" -ge 1 ] \
  || fail "No toFQDNs found in egress rules. Add a toFQDNs selector with matchName: 'example.com'"

# Check that matchName example.com is present
MATCH_NAME=$(kubectl get ciliumnetworkpolicy "$POLICY_NAME" -n "$NAMESPACE" \
  -o jsonpath='{.spec.egress[0].toFQDNs[0].matchName}')
[ "$MATCH_NAME" = "example.com" ] \
  || fail "toFQDNs[0].matchName must be 'example.com', got: '$MATCH_NAME'"

# Check port 443 is in the egress toPorts
PORT=$(kubectl get ciliumnetworkpolicy "$POLICY_NAME" -n "$NAMESPACE" \
  -o jsonpath='{.spec.egress[0].toPorts[0].ports[0].port}')
[ "$PORT" = "443" ] \
  || fail "toPorts[0].ports[0].port must be '443', got: '$PORT'. FQDN egress should restrict to HTTPS port."

echo ""
echo "==> FQDN policy '$POLICY_NAME' validated."
echo "    - endpointSelector: app=fqdn-client"
echo "    - egress toFQDNs:   matchName=example.com"
echo "    - port:             443/TCP"
echo ""
echo "KUBE{fqdn_policy_resolves_to_dns}"
