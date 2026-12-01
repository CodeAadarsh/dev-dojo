#!/usr/bin/env bash
set -uo pipefail

NAMESPACE="dojo-otel"
fail() { echo "FAIL: $1" >&2; exit 1; }

echo "==> Verifying: Collector Pipeline Fanout"

CONFIG=$(kubectl get configmap otel-collector-fanout-config -n "$NAMESPACE" \
  -o jsonpath='{.data.config\.yaml}' 2>/dev/null || echo "")

[ -n "$CONFIG" ] \
  || fail "ConfigMap otel-collector-fanout-config not found in namespace $NAMESPACE — run setup.sh first"

# --- Check 1: filter processor exists ---
echo "$CONFIG" | grep -qE "^[[:space:]]*filter" \
  || fail "No 'filter' processor found in the config. Add a filter/errors processor that keeps ERROR-status spans."

echo "    [OK] filter processor present"

# --- Check 2: filter processor references status_code or STATUS_CODE_ERROR ---
echo "$CONFIG" | grep -qE "(STATUS_CODE_ERROR|status\.code|status_code)" \
  || fail "The filter processor does not reference status code conditions. Use 'status.code != STATUS_CODE_ERROR' to filter for errors."

echo "    [OK] filter processor references status code"

# --- Check 3: two exporters defined ---
# Count lines that look like exporter declarations (top-level under exporters:)
EXPORTER_COUNT=$(echo "$CONFIG" | grep -cE "^[[:space:]]{2}[a-z].*:" || true)
# More robust: check for two distinct debug or file exporter entries
echo "$CONFIG" | grep -qE "debug/errors:|file/errors:|logging/errors:" \
  || fail "Only one exporter found. Add a second exporter for the errors-only pipeline (e.g., 'debug/errors:' with verbosity: detailed)."

echo "    [OK] errors-only exporter present"

# --- Check 4: two traces pipelines defined ---
PIPELINE_COUNT=$(echo "$CONFIG" | grep -cE "traces[/a-z]*:" || true)
[ "$PIPELINE_COUNT" -ge 2 ] \
  || fail "Only one traces pipeline found (count: $PIPELINE_COUNT). Add a second pipeline (e.g., 'traces/errors:') that uses the filter processor and routes to the errors exporter."

echo "    [OK] two or more traces pipelines defined"

# --- Check 5: errors pipeline references the filter processor ---
# Extract the errors pipeline block and check it uses the filter processor
ERRORS_PIPELINE=$(echo "$CONFIG" | awk '/traces\/errors:/,/^[[:space:]]{8}exporters:/' | head -20)
[ -n "$ERRORS_PIPELINE" ] \
  || fail "Could not find a 'traces/errors:' pipeline. The second pipeline must be named 'traces/errors'."

echo "$ERRORS_PIPELINE" | grep -qE "(filter)" \
  || fail "The 'traces/errors' pipeline does not include the filter processor in its processors list."

echo "    [OK] errors pipeline uses filter processor"

# --- Check 6: Collector pod is running with the new config ---
COLLECTOR_STATUS=$(kubectl get pod -n "$NAMESPACE" -l app=otel-collector-fanout \
  -o jsonpath='{.items[0].status.phase}' 2>/dev/null || echo "")

[ "$COLLECTOR_STATUS" = "Running" ] \
  || fail "OTel Collector pod is not Running (status: '$COLLECTOR_STATUS'). Check: kubectl logs -n $NAMESPACE -l app=otel-collector-fanout"

echo "    [OK] Collector pod is Running"

echo ""
echo "==> Verification passed."
echo "    The OTel Collector pipeline is correctly configured for fanout:"
echo "    - All traces  → debug exporter"
echo "    - Error traces only → debug/errors exporter (via filter processor)"
echo "    This pattern routes high-priority error traces to dedicated storage"
echo "    while sampling down success traces."
echo ""
echo "KUBE{fanout_pipeline_routes_errors_to_dedicated_exporter}"