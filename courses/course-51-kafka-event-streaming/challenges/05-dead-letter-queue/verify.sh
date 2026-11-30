#!/usr/bin/env bash
set -uo pipefail

NAMESPACE="dojo-kafka"
BOOTSTRAP="kafka-0.kafka-headless.dojo-kafka.svc.cluster.local:9092"

fail() { echo "FAIL: $1" >&2; exit 1; }

echo "==> Verifying: Dead Letter Queue"

# Check DLQ topic exists
kubectl exec kafka-client -n "$NAMESPACE" -- \
  kafka-topics.sh --bootstrap-server "$BOOTSTRAP" --list 2>/dev/null | grep -q "payments-dlq" \
  || fail "Topic 'payments-dlq' not found."

# Count messages in DLQ topic
DLQ_COUNT=$(kubectl exec kafka-client -n "$NAMESPACE" -- \
  kafka-run-class.sh kafka.tools.GetOffsetShell \
    --bootstrap-server "$BOOTSTRAP" \
    --topic payments-dlq \
    --time -1 2>/dev/null | \
  awk -F: '{sum += $3} END {print sum+0}')

echo "Messages in payments-dlq: $DLQ_COUNT"

[ "$DLQ_COUNT" -ge 100 ] || fail "Expected 100 messages in payments-dlq, found $DLQ_COUNT. Route all POISON: messages to the DLQ topic."

# Verify consumer group has committed offsets for payments-raw
LAG_OUTPUT=$(kubectl exec kafka-client -n "$NAMESPACE" -- \
  kafka-consumer-groups.sh \
    --bootstrap-server "$BOOTSTRAP" \
    --describe \
    --group payments-processor 2>/dev/null) || fail "Consumer group 'payments-processor' not found. Consume from payments-raw with --group payments-processor."

echo "$LAG_OUTPUT" | grep -q "payments-raw" \
  || fail "No offsets committed for 'payments-raw' in group 'payments-processor'."

# Check that all partitions of payments-raw have lag=0
NONZERO=$(echo "$LAG_OUTPUT" | awk 'NR>1 && $1 != "GROUP" && $6 != "" && $6 != "-" && $6+0 > 0 {print $0}')
[ -z "$NONZERO" ] || fail "Consumer group still has lag on payments-raw:
$NONZERO
Consume all messages (all 100 must be processed — either routed to DLQ or processed)."

echo ""
echo "==> DLQ verified: $DLQ_COUNT messages in payments-dlq, payments-raw lag = 0"
echo ""
echo 'KUBE{poison_pill_routed_to_dlq_main_topic_clear}'
