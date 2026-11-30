# Consumer Group Lag to Zero

## Context

Your team runs an analytics pipeline that consumes from a Kafka topic. The on-call alert fires: `consumer_group_lag > 0 for 10 minutes`. The SRE says "just drain it" — but how do you *verify* the drain is complete, and what does lag-zero actually mean at the offset level?

This challenge creates a realistic lag scenario and asks you to drain it, then verify programmatically that every partition's committed offset equals the log-end offset.

## Environment

After running `setup.sh`:

- Namespace: `dojo-kafka`
- Kafka StatefulSet: `kafka` (3 brokers, bitnami/kafka:3.7.0)
- Topic: `dojo-events` (6 partitions, replication-factor 1)
- 1000 messages produced to `dojo-events`
- Consumer group `dojo-analytics` has been created but has NOT consumed the messages yet
- A client pod `kafka-client` is available in the namespace

## Mission

1. Connect to the Kafka cluster from the `kafka-client` pod.
2. Consume all 1000 messages from the `dojo-events` topic using consumer group `dojo-analytics`.
3. Commit the offsets.
4. Confirm that consumer group lag is 0 on ALL partitions.
5. Run `verify.sh` to get the flag.

## Why This Matters

Consumer group lag is the primary health metric for event-driven systems. Lag = 0 means consumers are keeping up with producers in real time. Persistent lag means downstream services are receiving stale data. Understanding the offset model — `LOG-END-OFFSET - CURRENT-OFFSET` per partition — is foundational to operating any Kafka-based system.

The `kafka-consumer-groups.sh` tool is the standard way to inspect lag. In production, this is exposed via JMX (`kafka.consumer_group:type=consumer-group-metrics`) and scraped by Prometheus.

## Useful Commands

```bash
# Get a shell in the client pod
kubectl exec -it kafka-client -n dojo-kafka -- bash

# Inside the pod — list topics
kafka-topics.sh --bootstrap-server kafka-headless:9092 --list

# Describe consumer group offsets and lag
kafka-consumer-groups.sh \
  --bootstrap-server kafka-headless:9092 \
  --describe \
  --group dojo-analytics

# Consume from beginning (commits offsets on graceful exit)
kafka-console-consumer.sh \
  --bootstrap-server kafka-headless:9092 \
  --topic dojo-events \
  --group dojo-analytics \
  --from-beginning \
  --max-messages 1000
```
