# Consumers & Consumer Groups: Offset Management and Rebalance Protocols

> **Module 03 · Course 51** — Consumer groups are how Kafka delivers horizontal scalability to readers. The rebalance protocol — specifically how group members coordinate when consumers join or leave — has evolved dramatically between Kafka versions. Getting this wrong causes catastrophic processing pauses in production.

---

## Consumer Groups and Partition Assignment

A **consumer group** is a named set of consumer instances that collectively consume a topic. Each partition is assigned to exactly one consumer in the group. If the topic has 12 partitions and the group has 3 consumers, each consumer owns 4 partitions.

```
Topic: events (12 partitions)
Group: analytics-workers (3 consumers)

Consumer-A: partitions [0, 1, 2, 3]
Consumer-B: partitions [4, 5, 6, 7]
Consumer-C: partitions [8, 9, 10, 11]
```

If Consumer-B leaves, its 4 partitions must be reassigned. This is a **rebalance**.

A consumer that is not in any group processes all partitions independently (no coordination). This is used for internal Kafka tools, not application logic.

---

## Group Coordinator and Group Protocol

The **Group Coordinator** is a broker elected by hashing the group ID to a `__consumer_offsets` partition. Every group has one coordinator at any time. The coordinator manages:

- Heartbeats from consumers (liveness detection).
- Group membership changes (joins, leaves).
- Offset commits.

The **Group Protocol** defines how assignment decisions are made:

1. Each consumer sends a `JoinGroup` request to the coordinator.
2. The coordinator elects a **Group Leader** (usually the first consumer to join).
3. The coordinator sends the full member list to the leader.
4. The leader runs the **partition assignment strategy** locally and returns the assignments.
5. The coordinator distributes assignments via `SyncGroup` responses.

```
Consumer-A ──JoinGroup──► Coordinator
Consumer-B ──JoinGroup──► Coordinator
Consumer-C ──JoinGroup──► Coordinator

Coordinator ──"You are leader, here is member list"──► Consumer-A

Consumer-A runs assignment algorithm locally
Consumer-A ──SyncGroup with assignments──► Coordinator

Coordinator ──"Your partitions: [0,1,2,3]"──► Consumer-A
Coordinator ──"Your partitions: [4,5,6,7]"──► Consumer-B
Coordinator ──"Your partitions: [8,9,10,11]"──► Consumer-C
```

---

## Partition Assignment Strategies

```java
props.put("partition.assignment.strategy",
    "org.apache.kafka.clients.consumer.CooperativeStickyAssignor");
```

| Strategy | Behavior | Problem |
|----------|---------|---------|
| `RangeAssignor` | Assigns contiguous ranges per topic. Consumer-A gets [0,1,2,3], Consumer-B gets [4,5,6,7]. | Uneven with multiple topics. |
| `RoundRobinAssignor` | Distributes partitions in round-robin order across all topics. | Doesn't minimize partition movement. |
| `StickyAssignor` | Keeps existing assignments as much as possible, then fills gaps. | Still uses eager rebalance (stop-the-world). |
| `CooperativeStickyAssignor` | Sticky + incremental cooperative protocol. Partitions are only revoked from consumers that need to give them up. | None — this is the recommended default. |

---

## Eager vs Cooperative Rebalance Protocol

### Eager (Classic) Rebalance

The original rebalance protocol requires **all consumers to stop and revoke all their partitions** before new assignments are made. This is a stop-the-world event for the entire group.

```
Timeline:
t=0  Consumer-D joins
t=1  Coordinator triggers rebalance
t=2  Consumer-A, B, C revoke ALL partitions
t=2  ZERO partitions being processed (stop-the-world gap)
t=3  New assignments distributed
t=4  Consumers resume processing
```

For a group consuming millions of events/second, a 2–10 second stop-the-world rebalance means millions of unprocessed messages pile up. Consumer lag spikes. Downstream services starve.

### Cooperative (Incremental) Rebalance

Introduced in Kafka 2.4 and implemented by `CooperativeStickyAssignor`. The rebalance happens in two rounds:

**Round 1 — Plan the move:**
1. All consumers rejoin and report their current assignments.
2. The coordinator (via the leader) computes the target assignment.
3. Only the partitions that need to move are revoked. Partitions that stay put continue processing.

**Round 2 — Execute the move:**
1. Only the consumers losing partitions revoke them and rejoin.
2. Receiving consumers claim the newly available partitions.
3. All other consumers continue uninterrupted.

```
Timeline:
t=0  Consumer-D joins
t=1  Coordinator triggers round-1
t=2  Only partitions [0,1] need to move from Consumer-A to Consumer-D
t=2  Consumer-A, B, C, D CONTINUE processing 10 of 12 partitions
t=3  Partitions [0,1] transition
t=4  All 12 partitions processing again
```

The cooperative rebalance is strictly better unless you have a reason to use `StickyAssignor` (e.g., a client that doesn't support 2.4+).

---

## Offset Management

Kafka tracks consumer position as an **offset** — the offset of the next record to fetch. The consumer commits offsets to the `__consumer_offsets` topic after processing.

```java
// Auto commit (default, dangerous for exactly-once):
props.put("enable.auto.commit", "true");
props.put("auto.commit.interval.ms", "5000");

// Manual commit (recommended for correctness):
props.put("enable.auto.commit", "false");
// After processing:
consumer.commitSync();         // blocks until committed
consumer.commitAsync(callback); // non-blocking, fires callback
```

### The Auto-Commit Trap

Auto-commit commits the offset of the last *polled* record, not the last *processed* record. If your processing takes longer than `auto.commit.interval.ms` between polls and the consumer crashes, you lose records (they were committed but not processed). If your consumer crashes after processing but before committing, you reprocess (at-least-once).

Manual commit gives you control:

```java
while (true) {
    ConsumerRecords<String, String> records = consumer.poll(Duration.ofMillis(100));
    for (ConsumerRecord<String, String> record : records) {
        process(record);  // your business logic
    }
    consumer.commitSync();  // commit all offsets after full batch processed
}
```

For fine-grained control, commit per-partition:

```java
Map<TopicPartition, OffsetAndMetadata> offsets = new HashMap<>();
for (ConsumerRecord<String, String> record : records) {
    process(record);
    offsets.put(
        new TopicPartition(record.topic(), record.partition()),
        new OffsetAndMetadata(record.offset() + 1)
    );
}
consumer.commitSync(offsets);
```

---

## Heartbeats and Session Timeout

The consumer sends heartbeats to the group coordinator on a background thread. If `session.timeout.ms` elapses without a heartbeat, the coordinator considers the consumer dead and triggers a rebalance.

```properties
session.timeout.ms=45000     # max time to detect dead consumer
heartbeat.interval.ms=3000   # how often to send heartbeat (should be 1/3 of session.timeout.ms)
max.poll.interval.ms=300000  # max time between poll() calls before consumer is considered dead
```

The `max.poll.interval.ms` is distinct from `session.timeout.ms`. It guards against a consumer that is alive (sending heartbeats) but has stalled in processing — it hasn't called `poll()` in too long, so it's not making progress. If your batch processing takes longer than 5 minutes, increase `max.poll.interval.ms` or reduce your batch size.

---

## Consumer Lag

**Consumer lag** = (Log end offset) - (Current committed offset)

Lag = 0 means the consumer is caught up. Lag > 0 means unprocessed messages are waiting.

```bash
# Check lag with kafka-consumer-groups
kafka-consumer-groups.sh \
  --bootstrap-server localhost:9092 \
  --describe \
  --group my-group

GROUP           TOPIC      PARTITION  CURRENT-OFFSET  LOG-END-OFFSET  LAG
my-group        events     0          150234          150234          0
my-group        events     1          149876          149890          14
```

Lag is a critical operational metric. Alert when lag exceeds your SLA threshold (e.g., 10 seconds of message accumulation). Persistent growing lag means your consumer throughput is below producer throughput — scale up consumers (up to partition count) or optimize processing logic.

---

## Key Takeaways

- Consumer groups partition topic partitions among group members. Each partition goes to exactly one consumer.
- Use `CooperativeStickyAssignor` to avoid stop-the-world rebalances. The incremental protocol processes continuously during rebalance.
- Auto-commit is a correctness trap. Use manual `commitSync()` after confirmed processing.
- `session.timeout.ms` detects dead consumers. `max.poll.interval.ms` detects stalled consumers.
- Consumer lag is the primary operational health metric. Monitor it per partition.

---

## Debugging Consumer Groups

| Symptom | Likely cause | Fix |
|---------|-------------|-----|
| Lag growing continuously | Consumer throughput below producer throughput | Add more consumers (up to partition count); optimize per-record processing; increase `max.poll.records` and parallelize within poll loop |
| Frequent rebalances every few minutes | Consumer processing loop exceeds `max.poll.interval.ms` | Increase `max.poll.interval.ms`, reduce per-poll work, or offload slow processing to async workers with careful offset management |
| Records reprocessed after restart | `enable.auto.commit=true` committed offset before processing completed | Switch to `enable.auto.commit=false` and use `commitSync()` after confirmed processing |
| Consumer stuck at an old offset after restart | Offset stored in `__consumer_offsets` for a topic the consumer recreated | Check with `kafka-consumer-groups.sh --describe`; manually reset with `--reset-offsets --to-latest` if safe |
| `CommitFailedException` | Rebalance happened while commit was in-flight; member was kicked from group | Extend `max.poll.interval.ms`; commit more frequently (not just at end of batch) |
| `UNKNOWN_MEMBER_ID` error | Session timed out; consumer rejoined but commit used old generation | Ensure heartbeat interval is ≤ 1/3 of session timeout; upgrade to `CooperativeStickyAssignor` |
| Group coordinator unavailable | Broker hosting `__consumer_offsets` partition down | Check `__consumer_offsets` partition leaders; if majority of `__consumer_offsets` partitions are unavailable, the whole cluster has deeper issues |

### Diagnose each

```bash
# Consumer group lag per partition — primary operational health check
kafka-consumer-groups.sh \
  --bootstrap-server :9092 \
  --describe \
  --group my-group
# CURRENT-OFFSET vs LOG-END-OFFSET difference = LAG

# Reset offsets for a group (only when group is inactive)
kafka-consumer-groups.sh \
  --bootstrap-server :9092 \
  --group my-group \
  --topic events \
  --reset-offsets --to-latest \
  --execute

# List all consumer groups and their states
kafka-consumer-groups.sh --bootstrap-server :9092 --list
kafka-consumer-groups.sh --bootstrap-server :9092 --describe --all-groups --state
```

---

## Checkpoint

You're ready for the next module when you can, without looking anything up:

1. Explain the Group Coordinator's role and name the internal Kafka topic it uses to persist offsets.
2. Describe the two rounds of a cooperative rebalance and state what processing continues uninterrupted during each round.
3. Distinguish `session.timeout.ms` from `max.poll.interval.ms`; state which the heartbeat background thread controls.
4. Explain the auto-commit trap: in what exact failure scenario does `enable.auto.commit=true` cause record loss versus reprocessing?
5. Write (in pseudocode) the manual commit pattern that guarantees at-least-once processing with no premature commits.
6. Define consumer lag precisely. Name the CLI command and the two output columns that show it per partition.
7. State what happens when a consumer group has fewer consumers than partitions; state what happens when it has more than partitions.
8. State why `CooperativeStickyAssignor` is preferred over `StickyAssignor` and name the minimum Kafka version it requires.

➡ Module 04 — Partitioning and Replication: preferred leaders, log compaction, and tiered storage.
