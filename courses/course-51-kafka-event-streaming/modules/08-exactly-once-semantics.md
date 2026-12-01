# Exactly-Once Semantics: Transactions, Idempotence, and Two-Phase Commit

> **Module 08 · Course 51** — Exactly-once semantics (EOS) in Kafka is not a single switch. It is a composition of three distinct mechanisms: idempotent producers, transactions, and read-process-write atomicity in consumers. This module maps out the full protocol and explains where it breaks when misconfigured.

---

## The Three Delivery Semantics

| Semantic | Producer retries? | Consumer dedup? | Guarantee |
|----------|------------------|----------------|-----------|
| At-most-once | No | No | Messages may be lost, never duplicated |
| At-least-once | Yes | No | Messages never lost, may be duplicated |
| Exactly-once | Yes (idempotent) | Yes (via transactions) | No loss, no duplicates |

At-least-once is the default for most Kafka applications and is sufficient for idempotent processing (e.g., overwriting a database row by primary key). EOS matters when duplicates have business impact: financial transactions, inventory deductions, billing events.

---

## Layer 1: Idempotent Producer

The idempotent producer adds deduplication at the producer level per session. Each producer gets a **Producer ID (PID)** from the broker. Each record sent includes a **sequence number** per partition.

```
Producer sends: PID=42, partition=0, seq=0, batch=[record-A, record-B]
Broker receives: writes records, stores next expected seq=2
Producer ACK lost (network failure)
Producer retries: PID=42, partition=0, seq=0, batch=[record-A, record-B]
Broker receives: seq=0, expected=2 → DUPLICATE → silently drops
```

The sequence number is per-(PID, partition) pair. The broker keeps in-memory tracking of the last 5 sequences per producer per partition (configurable via `max.in.flight.requests.per.connection=5`).

**What it doesn't cover:**
- Cross-partition: if you write to partitions 0 and 1 in one "operation," idempotence doesn't make that atomic.
- Cross-session: on restart, the producer gets a new PID. The broker forgets the old sequences.

---

## Layer 2: Transactions

Transactions add atomic multi-partition writes. A **Transaction Coordinator** (a broker) manages the transaction lifecycle.

### Transaction State Machine

```
EMPTY → BEGIN_TX → ONGOING → PREPARE_COMMIT → COMPLETE_COMMIT
                            ↘ PREPARE_ABORT  → COMPLETE_ABORT
```

The state is stored in `__transaction_state` — a compact topic with 50 partitions by default. The coordinator for a given `transactional.id` is determined by:

```
hash(transactional.id) % __transaction_state.partitions → broker hosting that partition
```

### Full Protocol Walkthrough

```
1. initTransactions()
   → Coordinator assigns PID + epoch for this transactional.id
   → If previous incomplete transaction exists, it is aborted

2. beginTransaction()
   → Producer-local flag only. No broker call.

3. send(record to partition P)
   → Producer sends AddPartitionsToTxnRequest to coordinator (first time only for P)
   → Coordinator writes "partition P added to txn" to __transaction_state
   → Producer sends ProduceRequest(records) to partition P leader
   → Records written to P's log but NOT visible to read_committed consumers

4. commitTransaction()
   → Producer sends EndTxnRequest(COMMIT) to coordinator
   → Coordinator writes PREPARE_COMMIT to __transaction_state
   → Coordinator sends WriteTxnMarkersRequest to all participating partition leaders
   → Each leader writes a COMMIT marker to their log
   → Coordinator writes COMPLETE_COMMIT to __transaction_state

5. Consumer with isolation.level=read_committed
   → Receives records only after COMMIT marker is written to that partition
   → Aborted records are delivered as a "control batch" that the consumer skips
```

### The Two-Phase Commit Analogy

Kafka's transaction protocol mirrors the classic two-phase commit (2PC) pattern:

**Phase 1 (Prepare)**: Coordinator writes PREPARE_COMMIT. This is the point of no return — if the coordinator crashes here, it will recover the transaction from `__transaction_state` and complete it.

**Phase 2 (Commit)**: Coordinator sends WriteTxnMarkers to all partition leaders. Leaders write COMMIT markers. Consumers can now see the records.

The key difference from distributed 2PC: Kafka does not use distributed locks. The partition leaders don't "vote" to prepare. The coordinator makes all decisions unilaterally based on the transaction log. This avoids the blocking problem of classic 2PC.

---

## Layer 3: Read-Process-Write Atomicity

In a consume-transform-produce pipeline (like Kafka Streams), exactly-once requires that the **input offset commit** and the **output produce** are atomic:

```
1. Consumer reads offset 1000 from input-topic
2. Processing: transform the record
3. Producer writes result to output-topic (inside a transaction)
4. Consumer commits offset 1001 to __consumer_offsets (also inside the same transaction)
5. Transaction commits atomically
```

Step 4 uses `producer.sendOffsetsToTransaction()` — this sends the offset commit as a transactional write to `__consumer_offsets`, not as a regular offset commit. If the application crashes between steps 3 and 5, the transaction aborts, the offsets stay at 1000, and the application reprocesses record 1000. The output is not committed, so no duplicate in the output topic.

```java
producer.beginTransaction();
for (ConsumerRecord<K, V> record : records) {
    V processed = transform(record.value());
    producer.send(new ProducerRecord<>("output-topic", record.key(), processed));
}
// Commit input offsets as part of the same transaction
Map<TopicPartition, OffsetAndMetadata> offsets = currentOffsets(records);
producer.sendOffsetsToTransaction(offsets, consumer.groupMetadata());
producer.commitTransaction();
```

`consumer.groupMetadata()` returns the group ID + member ID + generation ID. The broker uses this to verify the consumer is still the active member of its group — zombie consumers cannot commit stale offsets.

---

## Common EOS Misconfigurations

**Consumer not using `read_committed`:**
```java
props.put("isolation.level", "read_committed"); // REQUIRED
// Default is "read_uncommitted" — sees records before the transaction commits
// This means EOS on the producer side does nothing for the consumer
```

**Multiple producer instances with same `transactional.id`:**
The second producer's `initTransactions()` will fence the first. Only one active producer per `transactional.id` is allowed. In a Kubernetes deployment with multiple replicas, each pod must have a unique `transactional.id` (e.g., derived from the pod name or partition assignment).

**Kafka Streams implicit EOS:**
Kafka Streams handles all of this automatically when `processing.guarantee=exactly_once_v2`. It assigns a stable `transactional.id` per task (derived from application ID + task ID), manages `sendOffsetsToTransaction`, and uses `read_committed` on its internal consumers. You never write this code manually in Streams.

---

## EOS Performance Cost

EOS is not free:
- Each transaction adds at least 2 extra RPCs (EndTxnRequest, WriteTxnMarkers).
- Consumers using `read_committed` buffer records until the COMMIT marker arrives, increasing memory usage and tail latency.
- The transaction coordinator is a hot broker — in high-throughput scenarios, consider increasing `__transaction_state` partitions.

For 99% of use cases, the overhead is under 10% throughput reduction. Measure before deciding EOS is too expensive.

---

## Key Takeaways

- EOS = idempotent producer (per-session dedup) + transactions (atomic multi-partition) + sendOffsetsToTransaction (atomic consume-produce).
- Consumers must use `isolation.level=read_committed` or transactions are invisible to them.
- Transactions implement a two-phase commit protocol. The coordinator writes PREPARE_COMMIT before sending markers — recovery is possible after coordinator crash.
- Each `transactional.id` can have only one active producer. In Kubernetes, derive IDs from stable identities (task ID, partition ID).
- Kafka Streams with `EXACTLY_ONCE_V2` handles all of this automatically.
