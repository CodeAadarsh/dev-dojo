# Exactly-Once Aggregation with Kafka Streams

## Context

You are building a real-time event counter: for each `user_id`, count how many events have been received. The system must guarantee exactly-once semantics — no double-counting even if the application crashes and restarts mid-batch.

The setup has:
- Input topic: `eos-input` (3 partitions) — pre-loaded with 300 events, 100 per user (users: `alice`, `bob`, `charlie`)
- Output topic: `eos-counts` (3 partitions) — where your Streams app should write aggregated counts
- A Kafka Streams application skeleton pre-deployed as a ConfigMap

## Mission

1. Create a Kafka Streams Java application configuration with `processing.guarantee=exactly_once_v2`.
2. The app reads from `eos-input`, groups by key (user_id), and counts events, writing to `eos-counts`.
3. Configure the Streams app as a Kubernetes Job in the `dojo-kafka` namespace.
4. Run the job until the output topic has the correct counts.
5. Run `verify.sh` to confirm and get the flag.

## What "Exactly Once" Means Here

A Streams application with EOS V2:
- Wraps each micro-batch (read + process + write + commit) in a Kafka transaction.
- If the application crashes, the transaction aborts. On restart, the same records are reprocessed.
- The output topic `eos-counts` receives counts only from committed transactions.
- A `read_committed` consumer of `eos-counts` sees no duplicates even across restarts.

## The Streams App ConfigMap

The app skeleton is in ConfigMap `eos-streams-app` in the `dojo-kafka` namespace. It is a properties file that the Streams app reads. Your task is to create a Job that runs the pre-built Streams app image with the correct configuration.

## Key Configuration

```properties
# The critical EOS setting
processing.guarantee=exactly_once_v2

# Application identity (used to generate transactional.id per task)
application.id=eos-word-count

# Input and output are wired via the topology (defined in the app)
bootstrap.servers=kafka-0.kafka-headless.dojo-kafka.svc.cluster.local:9092
```

## Checking Output

```bash
# Verify counts are written to eos-counts
kubectl exec kafka-client -n dojo-kafka -- \
  kafka-console-consumer.sh \
    --bootstrap-server kafka-0.kafka-headless.dojo-kafka.svc.cluster.local:9092 \
    --topic eos-counts \
    --from-beginning \
    --property print.key=true \
    --timeout-ms 5000
```

Expected output lines (order may vary):
```
alice	100
bob	100
charlie	100
```
