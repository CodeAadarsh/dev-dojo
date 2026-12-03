# Kafka Architecture: Brokers, KRaft, ISR, and Log Segments

> **Module 01 · Course 51** — Kafka's reputation for durability and throughput comes from specific, non-obvious design decisions. This module tears open the broker internals so you understand *why* Kafka behaves the way it does under failure, and why naive usage leads to data loss or dramatic latency spikes.

---

## The Broker Is a Dumb Log Appender

Kafka brokers do almost nothing fancy with your data. The core abstraction is the **log** — an ordered, immutable sequence of records on disk. Every topic partition is a log. Writes append to the end. Reads seek to an offset and scan forward. That's it.

This simplicity is the source of Kafka's performance:

- Sequential I/O is orders of magnitude faster than random I/O on spinning disks, and it saturates SSDs efficiently.
- The kernel's page cache does the heavy lifting — Kafka explicitly relies on the OS to cache hot log segments in RAM. You do not want a JVM heap competing with the page cache.
- Zero-copy: Kafka uses `sendfile(2)` (or `transferTo` in Java) to move data from the page cache to the network socket without copying through userspace.

```
Producer → socket recv buffer → page cache → disk
Consumer → disk → page cache → socket send buffer (zero-copy)
```

The broker never deserializes your message payload. It treats everything as bytes. Schema validation, transformation, deserialization — all of that is consumer-side or sits in a separate component (Schema Registry).

---

## Topic, Partition, Replica

A **topic** is a logical channel. It is sharded into **partitions**. Each partition is an independent ordered log. Partitions are the unit of parallelism: a consumer group with N consumers can process N partitions concurrently.

Each partition has a **replication factor**. If `replication.factor=3`, the broker cluster maintains three copies of every record. One copy is the **leader** — it handles all reads and writes. The others are **followers** (also called replicas) that pull from the leader.

```
Partition 0:  Leader=broker-1  Followers=[broker-2, broker-3]
Partition 1:  Leader=broker-2  Followers=[broker-1, broker-3]
Partition 2:  Leader=broker-3  Followers=[broker-1, broker-2]
```

This spread of leaders across brokers is called **partition leadership balance**. Without it, one broker handles all writes.

---

## In-Sync Replicas (ISR)

The ISR is the set of replicas that are "caught up" to the leader. A replica is in the ISR if it has fetched up to the leader's log end offset within `replica.lag.time.max.ms` (default 30 seconds). If a follower falls behind — network blip, GC pause, slow disk — the leader removes it from the ISR.

**Why ISR matters for durability:**

The producer `acks` configuration controls when the broker ACKs a write:

| `acks` | Meaning |
|--------|---------|
| `0` | Fire and forget. No ACK. Data loss guaranteed under any failure. |
| `1` | ACK after leader writes to its local log. Data loss if leader crashes before replication. |
| `-1` / `all` | ACK after all ISR members have written. No data loss if ISR ≥ 1 and min.insync.replicas is met. |

The critical interaction: `acks=all` with `min.insync.replicas=1` is NOT durable — if the ISR shrinks to just the leader (which satisfies `min.insync.replicas=1`), a leader crash loses data. The safe production configuration is:

```properties
acks=all
min.insync.replicas=2
replication.factor=3
```

This guarantees at least two copies are written before ACK, with one spare replica for failure.

---

## Log Segments

A partition log is not one infinite file. It is a series of **segments**. Each segment has:

- A log file: `<base-offset>.log` — the actual record data.
- An index file: `<base-offset>.index` — sparse offset-to-physical-position index.
- A time index: `<base-offset>.timeindex` — timestamp-to-offset mapping.

The segment is "active" (append-only) until it reaches `log.segment.bytes` (default 1 GB) or `log.roll.ms` (default 7 days), at which point it is sealed and a new active segment opens.

The broker uses the index to serve offset-based seeks efficiently. If a consumer requests offset 1,500,000, Kafka binary-searches the index to find the nearest indexed position, then scans forward in the log file to find that exact offset. Because the index is sparse (not every offset), the scan is bounded.

```
00000000000.log       00000000000.index
00001048576.log  ←── sealed segment
00002097152.log       currently active
```

Sealed segments are eligible for **retention** — the broker deletes or compacts them based on `log.retention.bytes`, `log.retention.ms`, or the topic's `cleanup.policy`.

---

## ZooKeeper vs KRaft

Historically, Kafka used Apache ZooKeeper to store cluster metadata: which broker is the controller, which partitions are assigned to which brokers, topic configurations, ACLs, consumer group offsets (pre-0.9). This created a hard operational dependency — a ZooKeeper ensemble alongside every Kafka cluster.

**KRaft** (Kafka Raft) replaces ZooKeeper entirely by embedding a Raft-based metadata log directly into the Kafka brokers. As of Kafka 3.3, KRaft is production-ready. As of Kafka 3.7, ZooKeeper mode is deprecated.

### KRaft Architecture

```
                    ┌──────────────────────────────────┐
                    │         KRaft Quorum             │
                    │  controller-1  controller-2  controller-3  │
                    │   (voter)       (voter)       (voter)   │
                    └──────────────┬───────────────────┘
                                   │ metadata log replication
                    ┌──────────────▼───────────────────┐
                    │   broker-1    broker-2    broker-3  │
                    │  (combined or separate role)       │
                    └────────────────────────────────────┘
```

A KRaft cluster has nodes with one of two roles:
- **Controller** (voter): participates in the Raft quorum, manages metadata.
- **Broker**: handles data plane (produce/consume).
- **Combined**: acts as both (suitable for development, avoid in production for large clusters).

The active controller (Raft leader) maintains the **metadata log** — a Kafka topic called `@metadata` on a dedicated internal topic. All metadata changes are appended to this log and replicated to followers via the Raft protocol. Brokers fetch the metadata log and maintain a local in-memory state.

### Why KRaft Is Better

| Dimension | ZooKeeper mode | KRaft |
|-----------|---------------|-------|
| Failover time | 30–120 seconds (ZK session timeout + controller election) | Milliseconds (Raft leader election) |
| Partition limit | ~200K practical | Millions (tested to 10M+) |
| Operational complexity | Two systems to operate, monitor, secure | One system |
| Metadata consistency | ZK watches + controller cache (eventual) | Strong via Raft |
| Cold startup | ZK sync required | Direct from metadata log |

### Controller Quorum

The quorum requires `(N/2)+1` voters to elect a leader. With 3 controllers, you need 2 to agree. With 5, you need 3. Never run 2 — that gives no fault tolerance. The standard production setup is 3 dedicated controller nodes.

```bash
# Check quorum status
kafka-metadata-quorum.sh --bootstrap-server :9092 describe --status

# Output shows:
# LeaderId: 1
# LeaderEpoch: 5
# HighWatermark: 103847
# MaxFollowerLag: 0
# MaxFollowerLagTimeMs: 12
# CurrentVoters: [1, 2, 3]
# CurrentObservers: [4, 5, 6]
```

---

## Partition Leadership Election

When a partition leader fails, Kafka must elect a new one. The new leader must come from the ISR — picking an out-of-sync replica would cause data loss.

The election algorithm:
1. Controller detects the leader is offline (via heartbeat timeout).
2. Controller picks the first replica in the ISR list (the **preferred replica** concept influences this list ordering).
3. Controller writes the new assignment to the metadata log.
4. All brokers observing the metadata log immediately update their routing.

**Unclean leader election** (`unclean.leader.election.enable=false` is the safe default): if the ISR is empty (all replicas are offline), Kafka refuses to elect an out-of-sync replica. The partition becomes unavailable until at least one ISR member comes back. Setting this to `true` allows data loss to maintain availability — a deliberate tradeoff.

---

## Key Takeaways

- Kafka is a distributed, replicated, ordered log. Performance comes from sequential I/O and zero-copy.
- ISR is the set of replicas that are caught up. `acks=all` + `min.insync.replicas=2` is the durable production default.
- Log segments enable efficient retention and compaction. The index enables O(log n) offset seeks.
- KRaft removes the ZooKeeper dependency. Faster failover, millions of partitions, one system to operate.
- Unclean leader election is the data-loss lever. Leave it off in production.

---

## Debugging Kafka Broker

Brokers fail in predictable ways. The metrics and log patterns below cover the most common failure modes.

| Symptom | Likely cause | Fix |
|---------|-------------|-----|
| `UnderReplicatedPartitions > 0` | Follower fell behind ISR; network or disk latency | Check `MaxFollowerLagTimeMs` via `kafka-metadata-quorum.sh describe --status`; look for GC pauses or disk I/O saturation on the lagging broker |
| Consumers not seeing recent writes | High watermark stalled — ISR member offline | Confirm all ISR replicas are alive; check `isr` field via `kafka-topics.sh --describe` for the partition |
| KRaft quorum lost (controller election loops) | Fewer than `(N/2)+1` controller voters reachable | Check `kafka-metadata-quorum.sh describe --status` for `CurrentVoters`; bring back the missing controller node |
| Broker OOMKilled | JVM heap too large, starving page cache | Reduce `-Xmx` to 4–6 GB; leave the rest for OS page cache |
| `Log segment not found` on consumer | Retention deleted segment before consumer caught up | Increase `log.retention.ms` or `log.retention.bytes`; alert on consumer lag before it exceeds retention window |
| `unclean.leader.election` rejected (partition offline) | ISR is empty; safe election refused | Either wait for an ISR member to recover, or deliberately set `unclean.leader.election.enable=true` knowing data loss will occur |
| Stale reads after leader change | Old leader still serving reads briefly | Expected during failover; `acks=all` on the write side is not affected — the stale leader rejects writes after epoch change |

### Diagnose each

```bash
# Under-replicated partitions — primary broker health signal
kafka-topics.sh --bootstrap-server :9092 --describe \
  --under-replicated-partitions

# KRaft quorum health
kafka-metadata-quorum.sh --bootstrap-server :9092 describe --status
# Watch: MaxFollowerLag and MaxFollowerLagTimeMs — both should be near 0

# Topic partition detail (Leader, Replicas, ISR)
kafka-topics.sh --bootstrap-server :9092 --describe --topic events

# Check broker log for ISR shrink events
grep "Shrinking ISR" /var/log/kafka/server.log | tail -20
```

---

## Checkpoint

You're ready for the next module when you can, without looking anything up:

1. Explain the difference between leader log end offset and high watermark; state what a consumer can read up to and why.
2. State what `acks=all` + `min.insync.replicas=2` guarantees that `acks=all` + `min.insync.replicas=1` does not.
3. Define ISR. Explain when a replica is removed from the ISR and what it must do to rejoin.
4. Describe KRaft's metadata log: what topic stores it, what nodes participate in the quorum, and why it replaced ZooKeeper.
5. Distinguish a sealed log segment from an active one; state the two conditions that cause a new segment to open.
6. State what `unclean.leader.election.enable=false` enforces and name the scenario where you'd set it to `true`.
7. Explain zero-copy (`sendfile`) and state why Kafka deliberately keeps JVM heap small relative to available RAM.
8. Walk through what happens to partition 0 when its leader broker dies: who detects it first, which protocol runs, what constraint determines the new leader.

➡ Module 02 — Producers: batching, `acks`, idempotence, and transactions.
