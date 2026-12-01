#!/usr/bin/env bash
set -uo pipefail

fail() { echo "FAIL: $1" >&2; exit 1; }

echo "==> Verifying: Hubble Metrics for Golden Signals"

# Get the hubble-metrics config
METRICS=$(kubectl get configmap cilium-config -n kube-system \
  -o jsonpath='{.data.hubble-metrics}' 2>/dev/null || echo "")

[ -n "$METRICS" ] \
  || fail "hubble-metrics key is empty in cilium-config. Set it to include dns, drop, http, and httpV2 metric strings."

# Check for dns metric (request rate proxy)
echo "$METRICS" | grep -q "^dns" \
  || fail "hubble-metrics must include a line starting with 'dns' (e.g., 'dns:query;ignoreAAAA') for DNS query rate metrics"

# Check for drop metric (error/policy drop rate)
echo "$METRICS" | grep -q "^drop" \
  || fail "hubble-metrics must include a line starting with 'drop' (e.g., 'drop:sourceContext=pod-short;destinationContext=pod-short') for drop rate metrics"

# Check for http metric (request rate + error rate)
echo "$METRICS" | grep -q "^http" \
  || fail "hubble-metrics must include a line starting with 'http' for HTTP request rate and error rate metrics (hubble_http_requests_total)"

# Check for httpV2 metric (latency histogram)
echo "$METRICS" | grep -q "^httpV2" \
  || fail "hubble-metrics must include a line starting with 'httpV2' for HTTP latency histogram metrics (hubble_http_request_duration_seconds)"

# Check sourceContext or labelsContext for cardinality (at least one)
echo "$METRICS" | grep -q "Context" \
  || fail "At least one metric string must include a Context parameter (e.g., sourceContext=pod-short or labelsContext=source_namespace) to add useful labels to Prometheus metrics"

echo ""
echo "==> Hubble metrics configuration validated:"
echo "$METRICS" | while IFS= read -r line; do
  [ -n "$line" ] && echo "    - $line"
done
echo ""
echo "KUBE{hubble_metrics_capture_golden_signals}"
