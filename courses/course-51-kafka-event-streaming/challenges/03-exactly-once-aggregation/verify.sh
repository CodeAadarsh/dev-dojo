#!/usr/bin/env bash
set -uo pipefail

NAMESPACE="dojo-kafka"
BOOTSTRAP="kafka-0.kafka-headless.dojo-kafka.svc.cluster.local:9092"

fail() { echo "FAIL: $1" >&2; exit 1; }

echo "==> Verifying: Exactly-Once Aggregation"

# Check eos-counts topic exists
kubectl exec kafka-client -n "$NAMESPACE" -- \
  kafka-topics.sh --bootstrap-server "$BOOTSTRAP" --list 2>/dev/null | grep -q "eos-counts" \
  || fail "Topic 'eos-counts' not found. Did you run setup.sh and the aggregation job?"

echo "==> Reading output from eos-counts topic..."
# Consume all records from eos-counts topic (5 second timeout)
COUNTS_RAW=$(kubectl exec kafka-client -n "$NAMESPACE" -- \
  kafka-console-consumer.sh \
    --bootstrap-server "$BOOTSTRAP" \
    --topic eos-counts \
    --from-beginning \
    --property print.key=true \
    --property key.separator="=" \
    --timeout-ms 8000 2>/dev/null) || true

[ -n "$COUNTS_RAW" ] || fail "No messages found in eos-counts. Run your aggregation job first."

echo "Raw output from eos-counts:"
echo "$COUNTS_RAW"

# Get the LAST value for each key (simulating a KTable compacted view)
# Format is: key=value, we want the last occurrence of each key
ALICE_COUNT=$(echo "$COUNTS_RAW" | grep "^alice=" | tail -1 | awk -F= '{print $2}')
BOB_COUNT=$(echo "$COUNTS_RAW" | grep "^bob=" | tail -1 | awk -F= '{print $2}')
CHARLIE_COUNT=$(echo "$COUNTS_RAW" | grep "^charlie=" | tail -1 | awk -F= '{print $2}')

[ -n "$ALICE_COUNT" ] || fail "No count found for key 'alice' in eos-counts. Check your topology writes keys correctly."
[ -n "$BOB_COUNT" ] || fail "No count found for key 'bob' in eos-counts."
[ -n "$CHARLIE_COUNT" ] || fail "No count found for key 'charlie' in eos-counts."

[ "$ALICE_COUNT" = "100" ] || fail "alice count is $ALICE_COUNT, expected 100. Check for duplicates or missing messages."
[ "$BOB_COUNT" = "100" ] || fail "bob count is $BOB_COUNT, expected 100."
[ "$CHARLIE_COUNT" = "100" ] || fail "charlie count is $CHARLIE_COUNT, expected 100."

echo ""
echo "==> Exactly-once aggregation verified."
echo "    alice=100 bob=100 charlie=100"
echo ""
echo 'KUBE{eos_idempotent_state_store_exactly_once}'
