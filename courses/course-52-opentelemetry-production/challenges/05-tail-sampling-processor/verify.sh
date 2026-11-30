#!/usr/bin/env bash
set -uo pipefail

NAMESPACE="dojo-otel"
fail() { echo "FAIL: $1" >&2; exit 1; }

echo "==> Verifying: Tail Sampling Processor"

CONFIG=$(kubectl get configmap otel-collector-tailsampling-config -n "$NAMESPACE" \
  -o jsonpath='{.data.config\.yaml}' 2>/dev/null || echo "")

[ -n "$CONFIG" ] \
  || fail "ConfigMap otel-collector-tailsampling-config not found in namespace $NAMESPACE — run setup.sh first"

# --- Check 1: tail_sampling processor block exists ---
echo "$CONFIG" | grep -qE "^[[:space:]]*tail_sampling" \
  || fail "No 'tail_sampling' processor found in the config. Add a tail_sampling: block under processors."

echo "    [OK] tail_sampling processor block found"

# --- Check 2: decision_wait is set ---
echo "$CONFIG" | grep -q "decision_wait:" \
  || fail "tail_sampling processor is missing 'decision_wait'. Add 'decision_wait: 10s' (or similar)."

echo "    [OK] decision_wait is configured"

# --- Check 3: policies block exists ---
echo "$CONFIG" | grep -q "policies:" \
  || fail "tail_sampling processor is missing 'policies:' block. Add at least two policies."

echo "    [OK] policies block found"

# --- Check 4: an error/status_code policy exists ---
echo "$CONFIG" | grep -q "status_code:" \
  || fail "No status_code policy found. Add a policy with 'type: status_code' and 'status_codes: [ERROR]' to keep 100% of error traces."

echo "    [OK] status_code policy found"

# --- Check 5: status_codes includes ERROR ---
echo "$CONFIG" | grep -qE "(ERROR|error)" \
  || fail "The status_code policy does not reference 'ERROR'. Add: status_code: {status_codes: [ERROR]}"

echo "    [OK] ERROR status code referenced in policy"

# --- Check 6: a probabilistic policy exists ---
echo "$CONFIG" | grep -q "probabilistic:" \
  || fail "No probabilistic policy found. Add a probabilistic policy with 'sampling_percentage: 10' to keep 10% of non-error traces."

echo "    [OK] probabilistic policy found"

# --- Check 7: sampling_percentage is 10 (or similar low value) ---
SAMPLING_PCT=$(echo "$CONFIG" | grep "sampling_percentage:" | grep -oE "[0-9]+" | head -1 || echo "")
[ -n "$SAMPLING_PCT" ] \
  || fail "Could not read sampling_percentage from the probabilistic policy."

[ "$SAMPLING_PCT" -le 15 ] \
  || fail "sampling_percentage is $SAMPLING_PCT% — it should be ~10% (between 1 and 15). Set: sampling_percentage: 10"

echo "    [OK] sampling_percentage: $SAMPLING_PCT%"

# --- Check 8: tail_sampling is in the pipeline processors list ---
echo "$CONFIG" | awk '/pipelines:/,0' | grep -q "tail_sampling" \
  || fail "tail_sampling is defined under processors but not included in the traces pipeline's processors list. Add it: processors: [memory_limiter, tail_sampling, batch]"

echo "    [OK] tail_sampling included in pipeline processors list"

# --- Check 9: Collector pod is running ---
COLLECTOR_STATUS=$(kubectl get pod -n "$NAMESPACE" -l app=otel-collector-tailsampling \
  -o jsonpath='{.items[0].status.phase}' 2>/dev/null || echo "")

[ "$COLLECTOR_STATUS" = "Running" ] \
  || fail "OTel Collector pod is not Running (status: '$COLLECTOR_STATUS'). Check logs: kubectl logs -n $NAMESPACE -l app=otel-collector-tailsampling"

echo "    [OK] Collector pod is Running"

echo ""
echo "==> Verification passed."
echo "    tail_sampling processor is correctly configured:"
echo "    - errors-policy: keeps 100% of ERROR traces (status_code policy)"
echo "    - probabilistic: keeps $SAMPLING_PCT% of remaining traces"
echo "    This achieves 100% error coverage with controlled volume on success paths."
echo ""
echo "KUBE{tail_sampling_keeps_errors_and_one_in_ten_ok}"