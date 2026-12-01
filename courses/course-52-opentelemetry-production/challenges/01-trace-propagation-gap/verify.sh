#!/usr/bin/env bash
set -uo pipefail

NAMESPACE="dojo-otel"
fail() { echo "FAIL: $1" >&2; exit 1; }

echo "==> Verifying: Trace Propagation Gap"

# Check the proxy-header-config ConfigMap exists
kubectl get configmap proxy-header-config -n "$NAMESPACE" > /dev/null 2>&1 \
  || fail "ConfigMap proxy-header-config not found in namespace $NAMESPACE — run setup.sh first"

# Check that traceparent is in the forwarded_headers
FORWARDED=$(kubectl get configmap proxy-header-config -n "$NAMESPACE" \
  -o jsonpath='{.data.forwarded_headers}')

echo "$FORWARDED" | grep -q "traceparent" \
  || fail "proxy-header-config does not include 'traceparent' in forwarded_headers. Add it and wait ~60s for the frontend pod to reload."

echo "    proxy-header-config includes 'traceparent'. Checking trace correlation..."

# Check the verification result ConfigMap for matching trace IDs
FRONTEND_TRACE=$(kubectl get configmap trace-verification-result -n "$NAMESPACE" \
  -o jsonpath='{.data.frontend_trace_id}' 2>/dev/null || echo "")
BACKEND_TRACE=$(kubectl get configmap trace-verification-result -n "$NAMESPACE" \
  -o jsonpath='{.data.backend_trace_id}' 2>/dev/null || echo "")
PROPAGATION_STATUS=$(kubectl get configmap trace-verification-result -n "$NAMESPACE" \
  -o jsonpath='{.data.propagation_status}' 2>/dev/null || echo "")

[ -n "$FRONTEND_TRACE" ] \
  || fail "trace-verification-result ConfigMap is missing frontend_trace_id — the verifier sidecar may not have run yet. Wait 60s and retry."

[ "$FRONTEND_TRACE" != "pending" ] \
  || fail "frontend_trace_id is still 'pending' — the frontend pod has not completed a cycle yet. Wait 30s and retry."

[ "$PROPAGATION_STATUS" = "PROPAGATED" ] \
  || fail "propagation_status is '$PROPAGATION_STATUS' (expected PROPAGATED). The frontend is still not forwarding traceparent. Check proxy-header-config and wait ~60s for the pod to reload."

[ "$FRONTEND_TRACE" = "$BACKEND_TRACE" ] \
  || fail "Trace ID mismatch: frontend sent '$FRONTEND_TRACE' but backend received '$BACKEND_TRACE'. The traceparent header is not being correctly forwarded."

# Validate trace ID format: 32 lowercase hex chars
echo "$FRONTEND_TRACE" | grep -qE '^[a-f0-9]{32}$' \
  || fail "frontend_trace_id '$FRONTEND_TRACE' is not a valid 32-char lowercase hex trace ID."

echo ""
echo "==> Verification passed."
echo "    Frontend trace ID: $FRONTEND_TRACE"
echo "    Backend trace ID:  $BACKEND_TRACE"
echo "    The W3C traceparent header is now flowing correctly across the service boundary."
echo ""
echo "KUBE{traceparent_header_bridges_service_boundaries}"