# Producers: acks, Batching, Idempotence, and Transactions

> **Module 02 · Course 51** — The Kafka producer is not a simple socket write. It buffers, batches, retries, and can optionally provide exactly-once delivery guarantees at the protocol level. Understanding these mechanics is the difference between a producer that loses data under load and one that handles broker failures transparently.

---

## The Producer Pipeline

When you call `producer.send(record)`, the record does NOT immediately hit the network. It goes through a pipeline:

```
producer.send(record)
      │
      ▼
  Serializer
      │
      ▼
  Partitioner  ─── assigns to partition P
      │
      ▼
  RecordAccumulator (in-memory buffer, per partition)
      │  batch fills up OR linger.ms expires
      ▼
  NetworkClient (Sender thread)
      │
      ▼
  Broker → ProduceResponse
```

The **RecordAccumulator** is a per-partition queue of `ProducerBatch` objects. Each batch accumulates records until either:
- The batch reaches `batch.size` bytes (default 16 KB), OR
- `linger.ms` milliseconds have elapsed (default 0 ms — no waiting).

Setting `linger.ms=5` means the producer waits up to 5 ms for more records before sending a batch, dramatically improving compression ratios and reducing per-request overhead.

---

## acks Configuration

The `acks` setting is a producer-side parameter that controls the broker's ACK behavior:

```java
props.put("acks", "all");  // most durable
```

- `acks=0`: Producer fires and forgets. No `RecordMetadata.offset()` is meaningful. Highest throughput, guaranteed message loss under any failure.
- `acks=1`: Leader writes to its local log, ACKs. If the leader fails before replication, messages that received an ACK can still be lost. Common for metrics/logs where loss is tolerable.
- `acks=all` (or `-1`): Leader ACKs only after all ISR members have written the batch. Combined with `min.insync.replicas=2`, this is the gold standard for durable delivery.

The tradeoff: `acks=all` adds latency proportional to the round-trip time to the slowest ISR member. Under normal conditions on a healthy cluster, this is single-digit milliseconds.

---

## Retries and Idempotent Producer

By default, the producer retries failed sends up to `retries` times (default `Integer.MAX_VALUE` in modern clients). This creates the classic at-least-once problem: a broker might write a batch and then crash before sending the ACK, causing the producer to retry and produce a duplicate.

**Idempotent producer** (`enable.idempotence=true`) solves this. The broker assigns each producer a **Producer ID (PID)** and tracks a **sequence number** per partition. If the broker receives a batch with the same (PID, partition, sequence), it deduplicates without error. The producer is at-most-once from the broker's perspective even if it retries.

```java
props.put("enable.idempotence", "true");
// This implicitly sets:
// acks=all, retries=MAX_VALUE, max.in.flight.requests.per.connection=5
```

The sequence number is a monotonically increasing integer maintained by the producer per partition. The broker rejects out-of-order batches (sequence gaps indicate lost messages, sequence duplicates are silently dropped).

**What idempotence does NOT provide:**
- It's per-session. If the producer restarts, it gets a new PID. Use transactions for cross-session exactly-once.
- It only deduplicates within a single partition. Cross-partition idempotence requires transactions.

---

## Compression

```java
props.put("compression.type", "lz4");  // or snappy, zstd, gzip
```

Compression happens at the batch level, not per-record. This is intentional — compressing a batch of similar records (e.g., JSON with repeated field names) is far more effective than compressing individual records.

| Codec | CPU cost | Ratio | Use case |
|-------|---------|-------|---------|
| `none` | None | 1x | Low latency absolute requirement |
| `gzip` | High | Best | Archival, cold topics |
| `snappy` | Low | Good | General throughput |
| `lz4` | Very low | Good | Recommended default for throughput |
| `zstd` | Moderate | Excellent | Best ratio/CPU tradeoff for modern hardware |

The broker stores records compressed. Consumers receive the compressed batch and decompress client-side. The broker never decompresses during replication — followers replicate the compressed bytes as-is.

---

## Transactions

Kafka transactions allow an atomic write across multiple partitions: either all writes commit or none are visible to consumers. This is the foundation of exactly-once semantics in Kafka Streams and careful producer code.

```java
props.put("enable.idempotence", "true");
props.put("transactional.id", "my-service-tx-1");

producer.initTransactions();

try {
    producer.beginTransaction();
    producer.send(new ProducerRecord<>("orders", key, orderData));
    producer.send(new ProducerRecord<>("inventory", key, inventoryUpdate));
    producer.commitTransaction();
} catch (ProducerFencedException e) {
    // Another instance with same transactional.id is active — this is an older zombie
    producer.close();
} catch (KafkaException e) {
    producer.abortTransaction();
}
```

### How Transactions Work Internally

1. **initTransactions**: Producer contacts the **Transaction Coordinator** (a broker elected by hashing the `transactional.id` to a `__transaction_state` partition). The coordinator assigns a **Producer Epoch** (monotonically increasing). Old producers with the same `transactional.id` and lower epoch are **fenced** — their subsequent sends are rejected.

2. **beginTransaction**: Producer-local state only. No broker interaction.

3. **send**: Producer sends records with the PID + epoch + sequence. Broker buffers them in the transaction but does not make them visible to consumers using `isolation.level=read_committed`.

4. **commitTransaction**: Producer sends `EndTransactionMarker` (COMMIT) to the transaction coordinator. The coordinator writes a COMMIT record to `__transaction_state`, then sends `WriteTxnMarkers` to all partition leaders. Leaders write the COMMIT marker to the partition log. Only then are the records visible to `read_committed` consumers.

5. **abortTransaction**: Same flow, but writes ABORT markers. Buffered records remain in the log but are skipped by `read_committed` consumers.

```
__transaction_state[N]:
  BEGIN  txn-id=my-service-tx-1 epoch=3
  PARTI  partitions=[orders-0, inventory-0]
  COMMT  txn-id=my-service-tx-1

orders-0 log:
  record(A) + record(B) + TxnMarker(COMMIT, epoch=3)

inventory-0 log:
  record(C) + TxnMarker(COMMIT, epoch=3)
```

A `read_committed` consumer buffers all records in an open transaction and only delivers them after seeing the COMMIT marker. Aborted records are skipped entirely.

---

## Producer Fencing and the Zombie Problem

Without producer epochs, a network partition could cause two producer instances with the same `transactional.id` to both believe they're active. The epoch mechanism prevents this:

- When `initTransactions` is called, the coordinator increments the epoch for this `transactional.id`.
- Any broker receiving a request from the old epoch rejects it with `ProducerFencedException`.
- The old producer must stop. It can no longer write.

This "zombie fencing" is why `transactional.id` must be stable and unique per producer instance across restarts — typically derived from a partition assignment in Kafka Streams.

---

## Key Takeaways

- Records are batched in the RecordAccumulator. `batch.size` and `linger.ms` control batch sizes.
- `acks=all` + `min.insync.replicas=2` is the durable write configuration.
- Idempotent producer (`enable.idempotence=true`) eliminates producer-level duplicates for a single session.
- Transactions provide atomic multi-partition writes. Consumer must use `isolation.level=read_committed` to see only committed data.
- Producer fencing via epochs prevents zombie producers. The `transactional.id` must be stable and unique.
