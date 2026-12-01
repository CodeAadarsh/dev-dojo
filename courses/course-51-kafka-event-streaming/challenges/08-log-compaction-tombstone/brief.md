# Log Compaction and Tombstone Inspection

## Context

A compacted Kafka topic `entity-state` holds entity state. Over time, records for many keys were updated and old values were removed by compaction. One special key `dojo-secret` has its last surviving value embedded in the topic. That value is the flag.

## About Log Compaction

Log compaction keeps the **last value per key**. After compaction:
- Keys with multiple writes retain only the latest value.
- Keys with a tombstone (null value) are eventually deleted (after `delete.retention.ms`).
- The surviving records represent the "current state" of all entities.

Compaction happens in the background. After `setup.sh`, the compaction may take a few minutes to complete. You may see intermediate values before compaction finishes.

## Mission

1. Consume the `entity-state` topic from the beginning with `--property print.key=true`.
2. Find the record with key `dojo-secret`.
3. The value of that record is the flag.

## Extraction Paths

**Path 1 — kafka-console-consumer with key printing:**
```bash
kubectl exec -it kafka-client -n dojo-kafka -- \
  kafka-console-consumer.sh \
    --bootstrap-server kafka-0.kafka-headless.dojo-kafka.svc.cluster.local:9092 \
    --topic entity-state \
    --from-beginning \
    --property print.key=true \
    --property key.separator="=" \
    --timeout-ms 10000 2>/dev/null | grep "^dojo-secret="
```

**Path 2 — All records with key/value:**
```bash
kubectl exec -it kafka-client -n dojo-kafka -- \
  kafka-console-consumer.sh \
    --bootstrap-server kafka-0.kafka-headless.dojo-kafka.svc.cluster.local:9092 \
    --topic entity-state \
    --from-beginning \
    --property print.key=true \
    --timeout-ms 10000 2>/dev/null
```

## Why This Matters

Log compaction is the foundation of:
- **Kafka as a distributed key-value store**: the compacted log IS the state.
- **Kafka Streams KTable**: a KTable changelog topic is a compacted topic. The KTable state store is rebuilt by replaying the compacted log from offset 0.
- **Debezium source connectors**: database state is replicated as a compacted Kafka topic. New consumers replay from offset 0 to get the full current state of the database table.

Understanding which records survive and which are tombstoned is essential for debugging state discrepancies in event-sourced systems.
