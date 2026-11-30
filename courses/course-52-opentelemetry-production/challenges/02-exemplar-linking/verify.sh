#!/usr/bin/env bash
set -uo pipefail

NAMESPACE="dojo-otel"
fail() { echo "FAIL: $1" >&2; exit 1; }

echo "==> Verifying: Exemplar Linking"

# --- Check 1: OTel Collector config has send_exemplars: true ---
COLLECTOR_CONFIG=$(kubectl get configmap otel-collector-exemplar-config -n "$NAMESPACE" \
  -o jsonpath='{.data.config\.yaml}' 2>/dev/null || echo "")

[ -n "$COLLECTOR_CONFIG" ] \
  || fail "ConfigMap otel-collector-exemplar-config not found in namespace $NAMESPACE — run setup.sh first"

echo "$COLLECTOR_CONFIG" | grep -q "send_exemplars:" \
  || fail "otel-collector-exemplar-config is missing 'send_exemplars' in the prometheus exporter config. Add 'send_exemplars: true' under the 'prometheus:' exporter."

echo "$COLLECTOR_CONFIG" | grep -qE "send_exemplars:\s*true" \
  || fail "otel-collector-exemplar-config has 'send_exemplars' but it is not set to 'true'. Fix: send_exemplars: true"

echo "    [OK] OTel Collector config has send_exemplars: true"

# --- Check 2: OTel Collector config has a transform or exemplar-related processor ---
# Accept either a transform processor with exemplar config or any explicit exemplar mention
echo "$COLLECTOR_CONFIG" | grep -qE "(transform:|exemplar)" \
  || fail "otel-collector-exemplar-config does not have a transform processor or any exemplar configuration. Add a transform processor that enables exemplar passthrough (or the exemplar_filter setting)."

echo "    [OK] OTel Collector config references exemplar processing"

# --- Check 3: Prometheus scrape config has enable_exemplar_storage: true ---
PROM_CONFIG=$(kubectl get configmap prometheus-scrape-config -n "$NAMESPACE" \
  -o jsonpath='{.data.prometheus\.yml}' 2>/dev/null || echo "")

[ -n "$PROM_CONFIG" ] \
  || fail "ConfigMap prometheus-scrape-config not found in namespace $NAMESPACE — run setup.sh first"

echo "$PROM_CONFIG" | grep -q "enable_exemplar_storage:" \
  || fail "prometheus-scrape-config is missing 'enable_exemplar_storage' in the otel-collector scrape job. Add 'enable_exemplar_storage: true' under the scrape job for otel-collector."

echo "$PROM_CONFIG" | grep -qE "enable_exemplar_storage:\s*true" \
  || fail "prometheus-scrape-config has 'enable_exemplar_storage' but it is not set to 'true'."

echo "    [OK] Prometheus scrape config has enable_exemplar_storage: true"

# --- Check 4: The otel-collector scrape job is the one with enable_exemplar_storage ---
OTEL_JOB_SECTION=$(echo "$PROM_CONFIG" | awk '/job_name: otel-collector/,/job_name:/' | head -20)
echo "$OTEL_JOB_SECTION" | grep -q "enable_exemplar_storage" \
  || fail "enable_exemplar_storage: true must be under the 'otel-collector' scrape job, not at global level."

echo "    [OK] enable_exemplar_storage is under the otel-collector job"

echo ""
echo "==> Verification passed."
echo "    Both the OTel Collector config and Prometheus scrape config are correctly"
echo "    configured for exemplar export and storage."
echo "    Exemplars in histogram buckets will now carry trace_id and span_id,"
echo "    enabling one-click navigation from a p99 latency spike to the trace."
echo ""
echo "KUBE{exemplars_link_metrics_to_traces_via_trace_id}"