#!/usr/bin/env bash
set -uo pipefail

NAMESPACE="dojo-cilium"

fail() { echo "FAIL: $1" >&2; exit 1; }

echo "==> Verifying: Identity-Based Service Isolation"

# --- iso-api-policy ---
kubectl get ciliumnetworkpolicy iso-api-policy -n "$NAMESPACE" > /dev/null 2>&1 \
  || fail "CiliumNetworkPolicy 'iso-api-policy' not found in namespace '$NAMESPACE'"

API_SELECTOR=$(kubectl get ciliumnetworkpolicy iso-api-policy -n "$NAMESPACE" \
  -o jsonpath='{.spec.endpointSelector.matchLabels.app}')
[ "$API_SELECTOR" = "iso-api" ] \
  || fail "iso-api-policy: endpointSelector.matchLabels.app must be 'iso-api', got: '$API_SELECTOR'"

API_FROM=$(kubectl get ciliumnetworkpolicy iso-api-policy -n "$NAMESPACE" \
  -o jsonpath='{.spec.ingress[0].fromEndpoints[0].matchLabels.app}')
[ "$API_FROM" = "iso-frontend" ] \
  || fail "iso-api-policy: ingress[0].fromEndpoints[0].matchLabels.app must be 'iso-frontend', got: '$API_FROM'"

API_PORT=$(kubectl get ciliumnetworkpolicy iso-api-policy -n "$NAMESPACE" \
  -o jsonpath='{.spec.ingress[0].toPorts[0].ports[0].port}')
[ "$API_PORT" = "8081" ] \
  || fail "iso-api-policy: ingress toPorts must include port 8081, got: '$API_PORT'"

# --- iso-db-policy ---
kubectl get ciliumnetworkpolicy iso-db-policy -n "$NAMESPACE" > /dev/null 2>&1 \
  || fail "CiliumNetworkPolicy 'iso-db-policy' not found in namespace '$NAMESPACE'"

DB_SELECTOR=$(kubectl get ciliumnetworkpolicy iso-db-policy -n "$NAMESPACE" \
  -o jsonpath='{.spec.endpointSelector.matchLabels.app}')
[ "$DB_SELECTOR" = "iso-db" ] \
  || fail "iso-db-policy: endpointSelector.matchLabels.app must be 'iso-db', got: '$DB_SELECTOR'"

DB_FROM=$(kubectl get ciliumnetworkpolicy iso-db-policy -n "$NAMESPACE" \
  -o jsonpath='{.spec.ingress[0].fromEndpoints[0].matchLabels.app}')
[ "$DB_FROM" = "iso-api" ] \
  || fail "iso-db-policy: ingress[0].fromEndpoints[0].matchLabels.app must be 'iso-api', got: '$DB_FROM'"

DB_PORT=$(kubectl get ciliumnetworkpolicy iso-db-policy -n "$NAMESPACE" \
  -o jsonpath='{.spec.ingress[0].toPorts[0].ports[0].port}')
[ "$DB_PORT" = "8082" ] \
  || fail "iso-db-policy: ingress toPorts must include port 8082, got: '$DB_PORT'"

# --- iso-frontend-policy ---
kubectl get ciliumnetworkpolicy iso-frontend-policy -n "$NAMESPACE" > /dev/null 2>&1 \
  || fail "CiliumNetworkPolicy 'iso-frontend-policy' not found in namespace '$NAMESPACE'"

FRONTEND_SELECTOR=$(kubectl get ciliumnetworkpolicy iso-frontend-policy -n "$NAMESPACE" \
  -o jsonpath='{.spec.endpointSelector.matchLabels.app}')
[ "$FRONTEND_SELECTOR" = "iso-frontend" ] \
  || fail "iso-frontend-policy: endpointSelector.matchLabels.app must be 'iso-frontend', got: '$FRONTEND_SELECTOR'"

echo ""
echo "==> All three identity isolation policies validated:"
echo "    iso-frontend-policy: endpointSelector=iso-frontend"
echo "    iso-api-policy:      endpointSelector=iso-api, allow from iso-frontend:8081"
echo "    iso-db-policy:       endpointSelector=iso-db, allow from iso-api:8082"
echo ""
echo "KUBE{identity_labels_enforce_zero_trust}"
