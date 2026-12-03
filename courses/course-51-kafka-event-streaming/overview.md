# Kafka & Event Streaming Engineering — Learning Path & Syllabus

> **Difficulty:** Advanced  
> **Topics:** kafka, streaming, event-driven, distributed, kafka-streams, kafka-connect, strimzi, schema-registry, kraft, eos

---

## About This Course

Go deep on Apache Kafka from first principles to production-grade operations. This course covers broker internals (ISR, log segments, KRaft quorum), producer and consumer mechanics (acks, idempotence, cooperative rebalancing), Kafka Streams windowing and state stores, Kafka Connect with exactly-once delivery, Avro schema evolution via Schema Registry, the full exactly-once semantics transaction protocol, OS and JVM performance tuning, and running Kafka on Kubernetes with Strimzi. Ten hands-on challenges span consumer group lag draining, rebalance storm analysis, EOS aggregation, schema compatibility enforcement, dead-letter queue routing, file-sink connectors, KRaft migration, log compaction tombstone inspection, mTLS authentication with Strimzi KafkaUser, and a Kafka Streams tumbling-window join.

---

## Modules

This course has **10 guided reading modules**. Work through them in order — each ends with a Checkpoint section to test your understanding before moving on.

### Module 01: Kafka Architecture: Brokers, KRaft, ISR, and Log Segments

> **Module 01 · Course 51** — Kafka's reputation for durability and throughput comes from specific, non-obvious design decisions. This module tears open the broker internals so you understand *why* Kafka behaves the way it does under failure, and why naive usage leads to data loss or dramatic latency spikes.

### Module 02: Producers: acks, Batching, Idempotence, and Transactions

> **Module 02 · Course 51** — The Kafka producer is not a simple socket write. It buffers, batches, retries, and can optionally provide exactly-once delivery guarantees at the protocol level. Understanding these mechanics is the difference between a producer that loses data under load and one that handles broker failures transparently.

### Module 03: Consumers & Consumer Groups: Offset Management and Rebalance Protocols

> **Module 03 · Course 51** — Consumer groups are how Kafka delivers horizontal scalability to readers. The rebalance protocol — specifically how group members coordinate when consumers join or leave — has evolved dramatically between Kafka versions. Getting this wrong causes catastrophic processing pauses in production.

### Module 04: Partitioning & Replication: Leadership Election, Log Compaction, Tiered Storage

> **Module 04 · Course 51** — Partitioning is Kafka's scalability mechanism; replication is its durability mechanism. This module covers how partition leaders are elected, what log compaction actually does to your data, and how tiered storage decouples retention from local disk cost.

### Module 05: Kafka Streams: KStream, KTable, State Stores, Windowing, Interactive Queries

> **Module 05 · Course 51** — Kafka Streams is a client-side library (no separate cluster needed) that turns Kafka into a stateful stream processing platform. This module covers the core abstractions, the RocksDB-backed state stores, windowing semantics, and how to expose state via interactive queries for real-time lookups without additional infrastructure.

### Module 06: Kafka Connect: Connectors, Converters, Transforms, and Exactly-Once

> **Module 06 · Course 51** — Kafka Connect is the integration layer between Kafka and the rest of your data infrastructure. It manages long-running data pipelines (databases ↔ Kafka ↔ data warehouses) without you writing producer/consumer boilerplate. This module covers how the framework works, what can go wrong, and how to achieve exactly-once delivery in Connect.

### Module 07: Schema Registry & Avro: Schema Evolution and Compatibility Modes

> **Module 07 · Course 51** — Raw bytes in Kafka are opaque. Without a contract on the shape of data, any change to a producer breaks all consumers simultaneously. Schema Registry + Avro solves this with versioned, centrally-managed schemas and compatibility guarantees enforced at produce time.

### Module 08: Exactly-Once Semantics: Transactions, Idempotence, and Two-Phase Commit

> **Module 08 · Course 51** — Exactly-once semantics (EOS) in Kafka is not a single switch. It is a composition of three distinct mechanisms: idempotent producers, transactions, and read-process-write atomicity in consumers. This module maps out the full protocol and explains where it breaks when misconfigured.

### Module 09: Performance Tuning: Producer/Consumer Throughput, OS Page Cache, JVM GC

> **Module 09 · Course 51** — Kafka's theoretical throughput ceiling is high. Hitting it in practice requires understanding the OS, JVM, and network layers. This module covers the tuning levers that matter — and the common mistakes that cause Kafka clusters to perform at 10% of their capability.

### Module 10: Kafka on Kubernetes with Strimzi: KafkaNodePool, KafkaConnect CR, Topic Operator

> **Module 10 · Course 51** — Running Kafka on Kubernetes without an operator is an exercise in pain: StatefulSets don't understand Kafka's broker roles, storage handling is fragile, and certificate management for mTLS is manual. Strimzi is the production-grade Kafka operator that handles all of this via Kubernetes-native custom resources.

---

## Challenges

This course has **10 hands-on challenges**. Each challenge plants a scenario in your terminal; you investigate and capture the flag.

| # | Challenge | Difficulty | Type | Est. | Points |
|---|-----------|-----------|------|------|--------|
| 1 | Consumer Group Lag to Zero | Hard | verifier | 45 min | 100 pts |
| 2 | Partition Rebalance Storm | Medium | discovery | 30 min | 75 pts |
| 3 | Exactly-Once Aggregation with Kafka Streams | Hard | verifier | 50 min | 100 pts |
| 4 | Schema Evolution: BACKWARD Compatibility | Medium | verifier | 35 min | 75 pts |
| 5 | Dead Letter Queue for Poison Messages | Hard | verifier | 45 min | 100 pts |
| 6 | Kafka Connect FileStreamSinkConnector | Medium | verifier | 30 min | 75 pts |
| 7 | ZooKeeper to KRaft Migration | Insane | verifier | 90 min | 150 pts |
| 8 | Log Compaction and Tombstone Inspection | Medium | discovery | 35 min | 75 pts |
| 9 | Strimzi mTLS Authentication | Hard | verifier | 55 min | 100 pts |
| 10 | Kafka Streams Tumbling Window Join | Insane | verifier | 90 min | 150 pts |

### Challenge Objectives

**1. Consumer Group Lag to Zero:** Deploy a Kafka cluster, produce 1000 messages into a topic, then consume all of them with a consumer group and verify that consumer group lag reaches zero across all partitions.
**2. Partition Rebalance Storm:** A consumer group was forced through a rebalance storm. The flag was hidden in a ConfigMap that tracks rebalance metadata. Find the ConfigMap in the dojo-kafka namespace and extract the flag.
**3. Exactly-Once Aggregation with Kafka Streams:** Configure and deploy a Kafka Streams application that aggregates event counts per key with exactly-once semantics (EOS V2). The verify.sh checks that the output topic has the expected idempotent counts.
**4. Schema Evolution: BACKWARD Compatibility:** A Schema Registry is deployed with an existing Avro schema for the orders topic. Add a nullable field 'discount_paise' with BACKWARD compatibility. Verify the schema passes the registry's compatibility check endpoint.
**5. Dead Letter Queue for Poison Messages:** 100 poison messages (malformed JSON) have been produced to the main topic. Configure error handling to route them to a dead-letter queue topic. Verify the DLQ has 100 messages and the main topic's processed count is 0 poison messages.
**6. Kafka Connect FileStreamSinkConnector:** Deploy Kafka Connect and configure a FileStreamSinkConnector to write all messages from the 'sink-test' topic to /tmp/sink-output.txt inside the Connect pod. Verify the file contains the expected content.
**7. ZooKeeper to KRaft Migration:** A ZooKeeper-mode Kafka cluster has 3 brokers with existing topics and data. Migrate it to KRaft mode using the kafka-storage and kafka-metadata-quorum tools without losing the existing topic data. Verify the metadata.version and quorum state via verify.sh.
**8. Log Compaction and Tombstone Inspection:** A compacted topic contains the flag hidden in a surviving compacted record. Find and extract the flag by consuming the compacted topic from the beginning and identifying the record that survived compaction.
**9. Strimzi mTLS Authentication:** Deploy Strimzi Kafka with mTLS listeners. Create a KafkaUser with TLS authentication. Use the generated client certificate to produce a message to a topic. Verify the user certificate and successful produce via verify.sh.
**10. Kafka Streams Tumbling Window Join:** Implement a 5-minute tumbling window join between two Kafka topics (orders and payments) using a bash aggregation approach. Write the join output to a results topic. Verify the output topic contains correctly matched order-payment pairs.

---

## Suggested Learning Order

```
Module 1: Kafka Architecture: Brokers, KRaft, ISR, and Log Segments
  ↓
Module 2: Producers: acks, Batching, Idempotence, and Transactions
  ↓
Module 3: Consumers & Consumer Groups: Offset Management and Rebalance Protocols
  ↓
Module 4: Partitioning & Replication: Leadership Election, Log Compaction, Tiered Storage
  ↓
Module 5: Kafka Streams: KStream, KTable, State Stores, Windowing, Interactive Queries
  ↓
Module 6: Kafka Connect: Connectors, Converters, Transforms, and Exactly-Once
  ↓
Module 7: Schema Registry & Avro: Schema Evolution and Compatibility Modes
  ↓
Module 8: Exactly-Once Semantics: Transactions, Idempotence, and Two-Phase Commit
  ↓
Module 9: Performance Tuning: Producer/Consumer Throughput, OS Page Cache, JVM GC
  ↓
Module 10: Kafka on Kubernetes with Strimzi: KafkaNodePool, KafkaConnect CR, Topic Operator
  ↓
Challenge 1: Consumer Group Lag to Zero
  ↓
Challenge 2: Partition Rebalance Storm
  ↓
Challenge 3: Exactly-Once Aggregation with Kafka Streams
  ↓
Challenge 4: Schema Evolution: BACKWARD Compatibility
  ↓
Challenge 5: Dead Letter Queue for Poison Messages
  ↓
Challenge 6: Kafka Connect FileStreamSinkConnector
  ↓
Challenge 7: ZooKeeper to KRaft Migration
  ↓
Challenge 8: Log Compaction and Tombstone Inspection
  ↓
Challenge 9: Strimzi mTLS Authentication
  ↓
Challenge 10: Kafka Streams Tumbling Window Join
```

> **Track your progress** using the platform — solved challenges show a checkmark on the course page, and each module page shows "Module X of Y" so you always know where you are.
