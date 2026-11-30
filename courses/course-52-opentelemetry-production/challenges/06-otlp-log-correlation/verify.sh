#!/usr/bin/env bash
set -uo pipefail

NAMESPACE="dojo-otel"
fail() { echo "FAIL: $1" >&2; exit 1; }

echo "==> Verifying: OTLP Log Correlation"

# --- Check 1: ConfigMap exists ---
kubectl get configmap log-app-config -n "$NAMESPACE" > /dev/null 2>&1 \
  || fail "ConfigMap log-app-config not found in namespace $NAMESPACE — run setup.sh first"

# --- Check 2: include_trace_id is set to true ---
INCLUDE_TRACE=$(kubectl get configmap log-app-config -n "$NAMESPACE" \
  -o jsonpath='{.data.include_trace_id}' 2>/dev/null | tr -d ' \n\r' || echo "")

[ -n "$INCLUDE_TRACE" ] \
  || fail "ConfigMap log-app-config is missing 'include_trace_id' field."

[ "$INCLUDE_TRACE" = "true" ] \
  || fail "include_trace_id is '$INCLUDE_TRACE' — it must be 'true'. Edit the ConfigMap: kubectl edit configmap log-app-config -n $NAMESPACE"

echo "    [OK] include_trace_id: true"

# --- Check 3: The log-correlation-result ConfigMap shows has_trace_id: true ---
HAS_TRACE=$(kubectl get configmap log-correlation-result -n "$NAMESPACE" \
  -o jsonpath='{.data.has_trace_id}' 2>/dev/null | tr -d ' \n\r' || echo "")

[ -n "$HAS_TRACE" ] \
  || fail "ConfigMap log-correlation-result not found or has no has_trace_id field — run setup.sh first"

[ "$HAS_TRACE" = "true" ] \
  || fail "has_trace_id is '$HAS_TRACE' in log-correlation-result. The pod may not have written a log with trace_id yet. Wait 20s after editing log-app-config and retry."

echo "    [OK] Log records contain trace_id"

# --- Check 4: sample_trace_id is a valid 32-char hex string ---
TRACE_VAL=$(kubectl get configmap log-correlation-result -n "$NAMESPACE" \
  -o jsonpath='{.data.sample_trace_id}' 2>/dev/null | tr -d ' \n\r' || echo "")

[ -n "$TRACE_VAL" ] \
  || fail "sample_trace_id is empty in log-correlation-result. Wait 20s and retry."

echo "$TRACE_VAL" | grep -qE '^[a-f0-9]{32}$' \
  || fail "sample_trace_id '$TRACE_VAL' is not a valid 32-char lowercase hex trace ID. The log format may be incorrect."

echo "    [OK] sample_trace_id is valid: $TRACE_VAL"

echo ""
echo "==> Verification passed."
echo "    Logs now include trace_id and span_id fields."
echo "    Sample trace_id: $TRACE_VAL"
echo "    With OTLP log export configured, these trace_ids will appear in Loki/Elasticsearch"
echo "    and enable one-click navigation from logs to traces in Grafana."
echo ""
echo "KUBE{otlp_logs_carry_trace_id_for_correlation}"