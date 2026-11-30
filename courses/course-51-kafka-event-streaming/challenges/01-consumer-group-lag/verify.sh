#!/usr/bin/env bash
set -uo pipefail

NAMESPACE="dojo-kafka"
BOOTSTRAP="kafka-0.kafka-headless.dojo-kafka.svc.cluster.local:9092"
GROUP="dojo-analytics"
TOPIC="dojo-events"

fail() { echo "FAIL: $1" >&2; exit 1; }

echo "==> Verifying consumer group lag for group: $GROUP on topic: $TOPIC"

# Get lag output for the group
LAG_OUTPUT=$(kubectl exec kafka-client -n "$NAMESPACE" -- \
  kafka-consumer-groups.sh \
    --bootstrap-server "$BOOTSTRAP" \
    --describe \
    --group "$GROUP" 2>/dev/null) || fail "Could not query consumer group. Is the group '$GROUP' registered? Run the consumer first."

echo "$LAG_OUTPUT"

# Check the group has partition assignments
echo "$LAG_OUTPUT" | grep -q "$TOPIC" || fail "Group '$GROUP' has no offsets for topic '$TOPIC'. Did you run the consumer with --group $GROUP?"

# Extract lag values using awk (no jq). Format: GROUP TOPIC PARTITION CURRENT-OFFSET LOG-END-OFFSET LAG ...
# The lag column is field 6 in the describe output (after header)
NONZERO=$(echo "$LAG_OUTPUT" | awk 'NR>1 && $1 != "GROUP" && $6 != "" && $6 != "-" && $6+0 > 0 {print $0}')

if [ -n "$NONZERO" ]; then
  fail "Consumer group still has non-zero lag on some partitions:
$NONZERO

Consume the remaining messages:
  kubectl exec -it kafka-client -n $NAMESPACE -- \\
    kafka-console-consumer.sh \\
      --bootstrap-server $BOOTSTRAP \\
      --topic $TOPIC \\
      --group $GROUP \\
      --from-beginning \\
      --max-messages 1000"
fi

# Count how many partitions have lag=0
ZERO_COUNT=$(echo "$LAG_OUTPUT" | awk 'NR>1 && $1 != "GROUP" && $6 == "0" {count++} END {print count+0}')

[ "$ZERO_COUNT" -ge 6 ] || fail "Expected all 6 partitions with lag=0, got $ZERO_COUNT. Check if all partitions were consumed."

echo ""
echo "==> All 6 partitions have lag=0. Consumer group is fully caught up."
echo ""
echo 'KUBE{consumer_group_lag_zero_all_partitions_drained}'
