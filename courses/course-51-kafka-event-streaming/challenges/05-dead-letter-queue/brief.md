# Dead Letter Queue for Poison Messages

## Context

Your payment processing consumer crashes whenever it encounters malformed JSON. Rather than blocking the entire partition waiting for a human to fix the bad message, you need to implement a **dead letter queue (DLQ)** pattern: messages that fail processing are routed to a separate `payments-dlq` topic, and normal messages continue flowing.

## Environment

After `setup.sh`:
- Topic `payments-raw` (3 partitions): 100 poison messages (malformed JSON starting with `POISON:`)
- Topic `payments-dlq` (1 partition): empty, ready to receive poison messages
- Topic `payments-processed` (3 partitions): where valid messages should go
- Client pod: `kafka-client` in `dojo-kafka`

## Mission

1. Consume from `payments-raw`.
2. For each message: if it starts with `POISON:`, route it to `payments-dlq`. Otherwise, route it to `payments-processed`.
3. Commit all offsets in `payments-raw` (consumer group `payments-processor`).
4. Run `verify.sh` to confirm `payments-dlq` has exactly 100 messages.

## Implementation

You can implement this in a bash pipeline inside the `kafka-client` pod:

```bash
kubectl exec -it kafka-client -n dojo-kafka -- bash
```

Inside the pod:
```bash
# Read from payments-raw, classify, route
kafka-console-consumer.sh \
  --bootstrap-server kafka-0.kafka-headless.dojo-kafka.svc.cluster.local:9092 \
  --topic payments-raw \
  --group payments-processor \
  --from-beginning \
  --max-messages 100 \
  --timeout-ms 15000 2>/dev/null | while read -r msg; do
    if echo "$msg" | grep -q "^POISON:"; then
      echo "$msg" | kafka-console-producer.sh \
        --bootstrap-server kafka-0.kafka-headless.dojo-kafka.svc.cluster.local:9092 \
        --topic payments-dlq
    else
      echo "$msg" | kafka-console-producer.sh \
        --bootstrap-server kafka-0.kafka-headless.dojo-kafka.svc.cluster.local:9092 \
        --topic payments-processed
    fi
  done
```

## Why DLQ Matters

Without a DLQ, a poison message causes one of two outcomes:
1. **Consumer blocks**: the consumer retries indefinitely, partition lag grows, downstream is starved.
2. **Consumer skips**: the message is committed and lost forever — no audit trail, no retry path.

A DLQ gives you a **park and investigate** semantics: bad messages are moved out of the hot path, the pipeline continues, and an operator can inspect the DLQ, fix the root cause (bad producer, schema mismatch, corrupted data), and replay from the DLQ when ready.

In Kafka Connect, the DLQ is configured via `errors.deadletterqueue.topic.name` and `errors.tolerance=all`.
