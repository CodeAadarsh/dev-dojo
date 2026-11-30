#!/usr/bin/env bash
set -uo pipefail

NAMESPACE="dojo-cilium"
POLICY_NAME="l7-allow-get"

fail() { echo "FAIL: $1" >&2; exit 1; }

echo "==> Verifying: L7 HTTP Policy Enforcement"

# Check the CiliumNetworkPolicy exists
kubectl get ciliumnetworkpolicy "$POLICY_NAME" -n "$NAMESPACE" > /dev/null 2>&1 \
  || fail "CiliumNetworkPolicy '$POLICY_NAME' not found in namespace '$NAMESPACE' — apply your policy first"

# Check endpointSelector selects app=dojo-backend
ENDPOINT_LABEL=$(kubectl get ciliumnetworkpolicy "$POLICY_NAME" -n "$NAMESPACE" \
  -o jsonpath='{.spec.endpointSelector.matchLabels.app}')
[ "$ENDPOINT_LABEL" = "dojo-backend" ] \
  || fail "endpointSelector.matchLabels.app must be 'dojo-backend', got: '$ENDPOINT_LABEL'"

# Check ingress fromEndpoints includes app=dojo-client
FROM_LABEL=$(kubectl get ciliumnetworkpolicy "$POLICY_NAME" -n "$NAMESPACE" \
  -o jsonpath='{.spec.ingress[0].fromEndpoints[0].matchLabels.app}')
[ "$FROM_LABEL" = "dojo-client" ] \
  || fail "ingress[0].fromEndpoints[0].matchLabels.app must be 'dojo-client', got: '$FROM_LABEL'"

# Check toPorts port is 8080
PORT=$(kubectl get ciliumnetworkpolicy "$POLICY_NAME" -n "$NAMESPACE" \
  -o jsonpath='{.spec.ingress[0].toPorts[0].ports[0].port}')
[ "$PORT" = "8080" ] \
  || fail "toPorts[0].ports[0].port must be '8080', got: '$PORT'"

# Check toPorts protocol is TCP
PROTO=$(kubectl get ciliumnetworkpolicy "$POLICY_NAME" -n "$NAMESPACE" \
  -o jsonpath='{.spec.ingress[0].toPorts[0].ports[0].protocol}')
[ "$PROTO" = "TCP" ] \
  || fail "toPorts[0].ports[0].protocol must be 'TCP', got: '$PROTO'"

# Check that an HTTP rule with method GET exists
HTTP_METHOD=$(kubectl get ciliumnetworkpolicy "$POLICY_NAME" -n "$NAMESPACE" \
  -o jsonpath='{.spec.ingress[0].toPorts[0].rules.http[0].method}')
[ "$HTTP_METHOD" = "GET" ] \
  || fail "toPorts[0].rules.http[0].method must be 'GET', got: '$HTTP_METHOD'. Add an L7 HTTP rule allowing GET."

echo ""
echo "==> CiliumNetworkPolicy '$POLICY_NAME' validated."
echo "    - endpointSelector: app=dojo-backend"
echo "    - fromEndpoints:    app=dojo-client"
echo "    - port:             8080/TCP"
echo "    - L7 HTTP rule:     method=GET (default-deny all other methods)"
echo ""
echo "KUBE{l7_policy_allows_get_denies_post}"
