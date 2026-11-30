# Streaming and Exactly-Once Semantics

In 2017 Uber published a detailed post-mortem about their "Surge pricing was double-applied" incident. The root cause: a Kafka consumer crashed after processing a fare event but before committing the offset. On restart, it reprocessed the event — and the surge calculation was not idempotent, so the same event was counted twice, inflating surge prices for a window of ~20 minutes. The fix wasn't just committing offsets earlier — it required rethinking the entire processing pipeline's delivery guarantee. This module explains what "exactly-once" actually means, how Kafka transactions achieve it, how Flink's Chandy-Lamport checkpoints provide exactly-once state, and the fundamental tension between performance and delivery guarantees.

---

## 1. Delivery Semantics: The Three Levels

### At-Most-Once

Send and forget. If the message is lost (network failure, crash), it is not retried.

```
Producer → Network (drop!) → Consumer
              │
              └── message never arrives; not retried
              
Guarantees: message is processed 0 or 1 times
Acceptable for: metrics reporting, logging (losing a few data points is OK)
```

### At-Least-Once

Retry until acknowledged. If the acknowledgement is lost, the message is resent.

```
Producer → Consumer → Consumer processes → Consumer crashes before ACK
Producer (timeout) → resend → Consumer processes AGAIN
              │
              └── message processed 2 times

Guarantees: message is processed 1 or more times
Acceptable for: operations that are idempotent (can safely be applied twice)
```

### Effectively-Once (Exactly-Once in Practice)

The consumer processes each message exactly once, even when messages are replicated and consumers crash. This is achieved via idempotency or transactional semantics.

**True "exactly-once" is impossible** in the general case (the Two Generals Problem applies). What production systems call "exactly-once" is really "idempotent at-least-once" — messages may be delivered multiple times but each delivery produces the same side effect as one delivery.

```
Delivery semantics vs processing guarantees:

"Exactly-once delivery" (network level) → impossible in general
"Exactly-once processing" (application level) → achievable via:
  1. Idempotent operations (safe to replay)
  2. Transactional producers (Kafka transactions)
  3. Deduplication at consumer (idempotency keys + dedup store)
```

---

## 2. Idempotency: The Foundation

An operation is **idempotent** if applying it multiple times has the same effect as applying it once.

```
Idempotent operations:
  SET counter = 5           (setting to a fixed value is idempotent)
  DELETE user WHERE id=X    (deleting an already-deleted row is a no-op)
  PUT /resources/123 {..}   (HTTP PUT by definition is idempotent)

Non-idempotent operations:
  counter += 1              (applying twice → +2)
  INSERT INTO orders VALUES (123, ...)  (applying twice → 2 rows)
  POST /payments {amount: 100}          (applying twice → 2 charges)
```

### Making Non-Idempotent Operations Idempotent

The pattern: attach a unique **idempotency key** to every mutation request. The server records "idempotency_key → result" in a durable store. On replay, return the stored result without re-executing.

```
Client:
  key = uuid4()
  POST /payments {amount: 100, idempotency_key: key}

Server:
  1. Check: has {key} been processed?
     a. Yes → return stored result
     b. No  → process payment, store (key → result), return result

Network failure:
  Client retries: POST /payments {amount: 100, idempotency_key: key}
  Server: key exists → returns stored result (no duplicate charge)
```

Stripe's API has used idempotency keys since 2013. The idempotency key store uses TTL (typically 24 hours) to avoid unbounded growth.

---

## 3. Kafka Transactions: Exactly-Once Read-Process-Write

Kafka's exactly-once semantic (EOS, introduced in Kafka 0.11) handles the specific pattern: **read from input topic, process, write to output topic**. This pattern is at the heart of stream processing.

### The Problem Without Transactions

```
Consumer reads message M from topic Input at offset 10
Consumer processes M → produces message M' to topic Output
Consumer crashes before committing offset 10

Consumer restarts:
  Reads M again (offset 10 is uncommitted)
  Produces M' again → M' appears TWICE in Output
```

### Kafka's Solution: Idempotent Producer + Transactional API

**Idempotent producer**: each producer is assigned a `producer_id` and `epoch`. Each message gets a sequence number. The broker deduplicates messages with the same (producer_id, epoch, sequence_number). This handles producer retries.

**Transactional producer**: wraps offset commits and output writes in a Kafka transaction:

```python
producer.init_transactions()

for batch in consumer:
    producer.begin_transaction()
    for record in batch:
        result = process(record)
        producer.send('output-topic', result)
    
    # Atomically: write to output AND commit input offset
    producer.send_offsets_to_transaction(
        {input_topic: batch.last_offset + 1},
        consumer_group_id
    )
    producer.commit_transaction()
```

The critical step: `send_offsets_to_transaction` writes the consumer offset as part of the Kafka transaction. This means the output write and the offset commit are **atomic** — either both succeed or neither is visible.

### Kafka Transaction Protocol (Simplified)

```
1. TransactionCoordinator (TC) assigned based on transactional_id
2. Producer sends BEGIN to TC → TC logs transaction as "Ongoing"
3. Producer sends records to partitions, tagged with transaction ID
4. Producer sends END_TRANSACTION to TC
5. TC sends PREPARE_COMMIT to all involved partitions
6. All partitions ACK PREPARE
7. TC logs COMMITTED (this is the commit point)
8. TC sends COMMIT to all partitions → they write transaction markers
9. Consumers with read_committed isolation skip uncommitted records
```

The "commit point" is step 7 — writing COMMITTED to the TC log. If the TC crashes after step 7, it recovers and replays steps 8–9. Consumers using `isolation.level=read_committed` only see records from committed transactions.

---

## 4. Chandy-Lamport Snapshots: Exactly-Once State in Distributed Systems

A stream processor like Flink maintains **state** (e.g., a running count per user). For exactly-once processing, the state must be consistent with the stream position: if we checkpoint state at "processed up to offset 100", we must later resume from offset 100 and replay exactly from that point.

### The Chandy-Lamport Global Snapshot Algorithm (1985)

Chandy and Lamport solved the problem of capturing a **consistent global snapshot** of a distributed system in which messages are in-flight.

**The challenge**: nodes process messages at different rates. When you take a snapshot, some messages may be in-flight (sent by one node but not yet received by another). A naive "pause all nodes and take a snapshot" approach is impractical in a streaming system.

### Flink's Asynchronous Barrier Snapshotting (ABS)

Flink's implementation is a specialization of Chandy-Lamport for directed acyclic dataflow graphs:

```
Source (Kafka partition 0)  ──┐
                               ├──► ProcessingNode1 ──► Sink
Source (Kafka partition 1)  ──┘

Checkpoint trigger:
  Source_0 reads offset 100, inserts BARRIER token into stream
  Source_1 reads offset 200, inserts BARRIER token into stream

                                        BARRIER
  Source_0: [msg1,msg2,...,msg100, ──[ B100 ]──, msg101,...]
  Source_1: [msg1,msg2,...,msg200, ──[ B200 ]──, msg201,...]
```

When ProcessingNode1 receives a barrier from **all** input streams, it:
1. Saves its local state to durable storage (async)
2. Forwards the barrier downstream
3. Resumes processing

The snapshot captures: {each source's offset, each node's state} at the moment all barriers have been received. This is a consistent global snapshot.

```
Timeline:
  t=0: Checkpoint triggered
  t=1: Source barriers injected
  t=2: Barriers arrive at ProcessingNode1 → snapshot state
  t=3: Barrier arrives at Sink → snapshot complete
  
Recovery from failure at t=4:
  Restore each operator's state from t=2 snapshot
  Replay source from saved offsets (t=1 positions)
  Result: exactly-once processing
```

**Alignment overhead**: if one input stream is slower than another, faster streams must buffer messages after their barrier until the slower stream's barrier arrives (barrier alignment). This adds latency proportional to the skew between input streams.

**Unaligned checkpoints** (Flink 1.11+): store in-flight messages as part of the checkpoint, eliminating alignment latency at the cost of larger checkpoints.

---

## 5. Event Time vs Processing Time

Stream processors must handle **late-arriving events** — events that arrive out of order because of network delays, out-of-order Kafka partitions, or mobile clients with intermittent connectivity.

### Processing Time

The simplest model: events are timestamped when they arrive at the processor.

```
Events arrive:  e1(10:00:01), e2(10:00:02), e3(10:00:03)
Processing time window [10:00:00, 10:00:10): all three events are in this window.
```

Problem: an event generated at 09:59:58 but arriving at 10:00:01 (3-second network delay) is counted in the wrong window.

### Event Time

Events carry their **generation timestamp**. The processor sorts by this timestamp.

```
Events (by generation time):  e1(09:59:58), e2(10:00:01), e3(10:00:02)
Event time window [09:59:50, 10:00:00): e1 belongs here, e2 and e3 belong to next window.
```

### Watermarks

The problem: if we process strictly in event time, how do we know when a window is "complete" and can be emitted? A late event might arrive hours later.

**Watermarks** are progress signals in the stream: "I am confident no event with event time < T will arrive after this point."

```
Stream:       e1(t=5)  e3(t=7)  e2(t=6)  W(t=4)  e5(t=9)  W(t=7)
                                           │                 │
                                      "No events           "No events
                                       before t=4"          before t=7"
                                       Window [0,4) is       Window [4,7) is
                                       complete, emit.       complete, emit.
```

**Watermark generation**: sources emit watermarks based on observed event times. `W(t) = max_seen_event_time - allowed_lateness`. The `allowed_lateness` parameter controls the tradeoff between latency (smaller allowed_lateness = emit sooner) and correctness (larger = wait for more stragglers).

**Late events**: events that arrive after the window's watermark was emitted. Options: drop them, side-output them (for separate analysis), or update the window result (triggers in Flink).

---

## Debugging

**1. Monitor consumer lag per partition, not just aggregate.** A consumer that's behind on partition 3 of a 10-partition topic looks fine in aggregate metrics but is processing stale data for 10% of keys.

**2. Trace exactly-once failures with idempotency key collisions.** If your dedup store TTL is too short, old idempotency keys expire and duplicate requests succeed. Set TTL to your maximum client retry window + a safety margin.

**3. Debug Flink checkpoint failures with checkpoint duration histogram.** If checkpoints take > 1× of checkpoint_interval, they overlap and backup. The root cause is usually: state too large, slow storage, or barrier alignment delay from skewed sources.

**4. Distinguish producer retries from consumer retries.** A Kafka producer retry (same message resent because ACK was lost) is handled by the idempotent producer automatically. A consumer retry (message reprocessed because offset wasn't committed) requires application-level idempotency or transactions.

**5. Monitor Kafka transaction coordinator for stalled transactions.** A transaction stuck in ONGOING state (the producer died mid-transaction) holds up consumers using `read_committed`. Run `kafka-transactions.sh describe-producers` to find stalled producers and use `abort-transaction` if necessary.

---

## Checkpoint

**Q1.** A Kafka consumer reads messages, calls `processMessage(m)`, and then commits the offset. What delivery semantic does this implement? What happens if the consumer crashes between `processMessage` and the offset commit?

**A1.** This implements at-least-once. If the consumer crashes after processing but before committing, on restart it re-reads and re-processes the same message. If `processMessage` is not idempotent, this causes duplicate effects.

**Q2.** Why is "exactly-once delivery" technically impossible over an unreliable network, and what do systems mean when they claim exactly-once semantics?

**A2.** Exactly-once delivery is impossible because a network can drop messages and their ACKs arbitrarily (the Two Generals Problem). The sender cannot distinguish "message not received" from "message received but ACK lost." What systems call "exactly-once" is "idempotent at-least-once": messages may be delivered 1+ times, but each delivery produces the same observable state as one delivery, via idempotency keys, transactional semantics, or deduplication.

**Q3.** In Kafka's transactional API, what is the "commit point" and what happens if the transaction coordinator crashes exactly at that moment?

**A3.** The commit point is when the transaction coordinator writes "COMMITTED" to its own partition (step 7). If it crashes after writing COMMITTED but before notifying partitions, on recovery it reads the COMMITTED record and replays the notification to all partitions. If it crashes before writing COMMITTED, the transaction is in ONGOING state — on recovery, the coordinator aborts it after a timeout. The commit point's atomicity is guaranteed by Kafka's own replication.

**Q4.** What is a Flink watermark, and how does `allowed_lateness` affect window result latency?

**A4.** A watermark W(t) is a progress signal asserting "no event with event time < t will arrive after this point." A window closes and emits when the watermark passes the window's end time. `allowed_lateness` subtracts from the max observed event time to compute the watermark: `W = max_seen - allowed_lateness`. Larger `allowed_lateness` → watermarks advance more slowly → windows close later → higher latency but fewer dropped late events. Smaller value → lower latency but more late events are missed.

**Q5.** Explain the difference between barrier alignment and unaligned checkpoints in Flink, and why unaligned checkpoints can produce larger checkpoints.

**A5.** Barrier alignment: when a Flink operator has multiple inputs, it buffers records arriving after a barrier on fast inputs until the barrier arrives on all inputs. This ensures the checkpoint is consistent but adds latency proportional to input skew. Unaligned checkpoints: instead of waiting, the operator immediately snapshots and includes all buffered (in-flight) records as part of the checkpoint state. This eliminates alignment latency but makes checkpoints larger (they include all buffered records, not just operator state).

---

➡ Next: **Module 10 — Debugging Production Distributed Systems** — the dark art of diagnosing what goes wrong when "it works in staging."
