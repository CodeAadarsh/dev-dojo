# Solution: Dead Letter Queue for Poison Messages

## Step 1: Consume from payments-raw and route messages

```bash
kubectl exec -it kafka-client -n dojo-kafka -- bash << 'SHELL'
kafka-console-consumer.sh \
  --bootstrap-server kafka-0.kafka-headless.dojo-kafka.svc.cluster.local:9092 \
  --topic payments-raw \
  --group payments-processor \
  --from-beginning \
  --max-messages 100 \
  --timeout-ms 15000 2>/dev/null | while IFS= read -r msg; do
    if echo "$msg" | grep -q "^POISON:"; then
      printf '%s\n' "$msg" | kafka-console-producer.sh \
        --bootstrap-server kafka-0.kafka-headless.dojo-kafka.svc.cluster.local:9092 \
        --topic payments-dlq 2>/dev/null
    else
      printf '%s\n' "$msg" | kafka-console-producer.sh \
        --bootstrap-server kafka-0.kafka-headless.dojo-kafka.svc.cluster.local:9092 \
        --topic payments-processed 2>/dev/null
    fi
  done
SHELL
```

## Step 2: Confirm DLQ count

```bash
kubectl exec kafka-client -n dojo-kafka -- \
  kafka-run-class.sh kafka.tools.GetOffsetShell \
    --bootstrap-server kafka-0.kafka-headless.dojo-kafka.svc.cluster.local:9092 \
    --topic payments-dlq \
    --time -1
```

Expected: total offset = 100 (all 3 partition offsets sum to 100).

## Step 3: Run verify.sh

```bash
./verify.sh
```

## Why This Matters

The DLQ pattern solves the **poison pill** problem. A poison pill is any message that causes a consumer to fail on processing. Without a DLQ, the options are:

1. **Infinite retry**: Consumer retries forever, partition is blocked. All downstream processing halts.
2. **Skip (commit without processing)**: Message is permanently lost. No audit trail.

The DLQ gives a third path: move the bad message out of the hot path, commit the offset, and continue. The DLQ becomes the investigation queue — operators can:
- Read DLQ messages to understand the failure mode.
- Fix the root cause (producer bug, schema change, data corruption).
- Replay from the DLQ to the original topic if appropriate.

## Production DLQ with Kafka Connect

In a Connect pipeline, DLQ is built in:

```json
{
  "errors.tolerance": "all",
  "errors.deadletterqueue.topic.name": "payments-dlq",
  "errors.deadletterqueue.topic.replication.factor": "3",
  "errors.deadletterqueue.context.headers.enable": "true"
}
```

`context.headers.enable=true` adds error metadata headers to each DLQ message: `__connect.errors.topic`, `__connect.errors.partition`, `__connect.errors.offset`, `__connect.errors.exception.message`. This makes debugging DLQ contents much easier.
