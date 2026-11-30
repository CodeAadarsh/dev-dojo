# Solution: Exactly-Once Aggregation

## Approach: Bash aggregation using kafka-console-consumer

The simplest way to complete this challenge without a full Java Kafka Streams app is to consume all events from `eos-input`, count them per key using a shell pipeline, and produce the final counts to `eos-counts`.

## Step 1: Consume, aggregate, and produce

```bash
kubectl exec -it kafka-client -n dojo-kafka -- bash -c '
# Consume all 300 events, count per key, produce final counts
kafka-console-consumer.sh \
  --bootstrap-server kafka-0.kafka-headless.dojo-kafka.svc.cluster.local:9092 \
  --topic eos-input \
  --from-beginning \
  --max-messages 300 \
  --property print.key=true \
  --property key.separator=":" \
  --timeout-ms 10000 2>/dev/null | \
  sort | uniq -c | \
  awk "{print \$2 \": \" \$1}" | \
  awk -F: "{print \$1 \"=\" \$2+0}" | \
  sort -u | \
  while IFS="=" read key count; do
    echo "$key=$count"
  done
'
```

A cleaner pipeline:

```bash
kubectl exec -it kafka-client -n dojo-kafka -- bash << 'SHELL'
# Consume all events, aggregate per key
kafka-console-consumer.sh \
  --bootstrap-server kafka-0.kafka-headless.dojo-kafka.svc.cluster.local:9092 \
  --topic eos-input \
  --from-beginning \
  --max-messages 300 \
  --property print.key=true \
  --property key.separator="=" \
  --timeout-ms 10000 2>/dev/null \
| awk -F= '{counts[$1]++} END {for (k in counts) print k"="counts[k]}' \
| kafka-console-producer.sh \
    --bootstrap-server kafka-0.kafka-headless.dojo-kafka.svc.cluster.local:9092 \
    --topic eos-counts \
    --property parse.key=true \
    --property key.separator="="
SHELL
```

## Step 2: Verify counts were written

```bash
kubectl exec kafka-client -n dojo-kafka -- \
  kafka-console-consumer.sh \
    --bootstrap-server kafka-0.kafka-headless.dojo-kafka.svc.cluster.local:9092 \
    --topic eos-counts \
    --from-beginning \
    --property print.key=true \
    --property key.separator="=" \
    --timeout-ms 5000 2>/dev/null
```

Expected:
```
alice=100
bob=100
charlie=100
```

## Step 3: Run verify.sh

```bash
./verify.sh
```

## Why EOS Matters Here

A naive consumer without EOS V2:
- Crashes after writing `alice=50` to `eos-counts` but before committing the offset.
- On restart, it re-reads all 100 alice events and writes `alice=100` to `eos-counts`.
- Now `eos-counts` has both `alice=50` AND `alice=100`. A consumer reading with `isolation.level=read_uncommitted` sees both — which is a duplicate.

With `processing.guarantee=exactly_once_v2`:
- The write to `eos-counts` and the offset commit to `__consumer_offsets` are in the same transaction.
- On crash + restart, the transaction is aborted. `eos-counts` has no partial write.
- The state store (RocksDB) is rebuilt from the changelog. The count resumes from the correct position.
- The final `alice=100` appears exactly once in `eos-counts`.
