#!/usr/bin/env bash
set -uo pipefail

NAMESPACE="dojo-kafka"
BOOTSTRAP="kafka-0.kafka-headless.dojo-kafka.svc.cluster.local:9092"

fail() { echo "FAIL: $1" >&2; exit 1; }

echo "==> Verifying: Windowed Join Output"

# Check the results topic exists
kubectl exec kafka-client -n "$NAMESPACE" -- \
  kafka-topics.sh --bootstrap-server "$BOOTSTRAP" --list 2>/dev/null | grep -q "order-payment-results" \
  || fail "Topic 'order-payment-results' not found."

# Count messages in results topic
RESULTS_COUNT=$(kubectl exec kafka-client -n "$NAMESPACE" -- \
  kafka-run-class.sh kafka.tools.GetOffsetShell \
    --bootstrap-server "$BOOTSTRAP" \
    --topic order-payment-results \
    --time -1 2>/dev/null | \
  awk -F: '{sum += $3} END {print sum+0}')

echo "Messages in order-payment-results: $RESULTS_COUNT"

[ "$RESULTS_COUNT" -ge 10 ] \
  || fail "Expected at least 10 messages in order-payment-results, found $RESULTS_COUNT. Join all 10 order-payment pairs."

# Read all results
RESULTS=$(kubectl exec kafka-client -n "$NAMESPACE" -- \
  kafka-console-consumer.sh \
    --bootstrap-server "$BOOTSTRAP" \
    --topic order-payment-results \
    --from-beginning \
    --property print.key=true \
    --property key.separator="=" \
    --timeout-ms 10000 2>/dev/null) || true

echo "Results from order-payment-results:"
echo "$RESULTS"

# Check that ord-1 through ord-10 appear as keys
for i in $(seq 1 10); do
  echo "$RESULTS" | grep -q "^ord-${i}=" \
    || fail "ord-${i} not found in order-payment-results. Join must include all 10 orders."
done

# Check that the value format is amount|payment_ref (contains a pipe char)
echo "$RESULTS" | grep -q "|" \
  || fail "Result values must be in format 'amount|payment_ref' (pipe-separated). Check your join output format."

# Spot-check ord-1: should have 1000|PAY-aa1001
ORD1_VALUE=$(echo "$RESULTS" | grep "^ord-1=" | tail -1 | cut -d= -f2-)
[ -n "$ORD1_VALUE" ] || fail "ord-1 not found in results."
echo "$ORD1_VALUE" | grep -q "1000" \
  || fail "ord-1 value '$ORD1_VALUE' should contain amount '1000'."
echo "$ORD1_VALUE" | grep -q "PAY-aa1001" \
  || fail "ord-1 value '$ORD1_VALUE' should contain payment ref 'PAY-aa1001'."

echo ""
echo "==> Windowed join verified."
echo "    All 10 order-payment pairs joined and written to order-payment-results"
echo ""
echo 'KUBE{tumbling_window_join_emitted_correct_aggregate}'
