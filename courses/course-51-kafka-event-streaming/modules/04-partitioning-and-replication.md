# Partitioning & Replication: Leadership Election, Log Compaction, Tiered Storage

> **Module 04 · Course 51** — Partitioning is Kafka's scalability mechanism; replication is its durability mechanism. This module covers how partition leaders are elected, what log compaction actually does to your data, and how tiered storage decouples retention from local disk cost.

---

## Partition Leadership: The Preferred Replica

Every partition has a **preferred replica** — the first broker listed in the `replicas` array in the partition's metadata. When a cluster is healthy, Kafka tries to keep the preferred replica as the leader. This is **preferred replica leader election** (auto-rebalancing).

```bash
# Topic with 3 partitions, replication-factor=3, 3 brokers
kafka-topics.sh --describe --topic events --bootstrap-server :9092

Topic: events  Partition: 0  Leader: 1  Replicas: 1,2,3  Isr: 1,2,3
Topic: events  Partition: 1  Leader: 2  Replicas: 2,1,3  Isr: 2,1,3
Topic: events  Partition: 2  Leader: 3  Replicas: 3,1,2  Isr: 3,1,2
```

Preferred replicas are broker 1, 2, and 3 for partitions 0, 1, 2 respectively. When broker 1 goes down and comes back, it won't automatically reclaim partition 0's leadership unless `auto.leader.rebalance.enable=true` (default true) or you trigger it manually:

```bash
kafka-leader-election.sh --bootstrap-server :9092 \
  --election-type PREFERRED \
  --all-topic-partitions
```

---

## Log Compaction

Log compaction is an alternative retention strategy to time/size-based deletion. Instead of deleting records older than X days, compaction **keeps the last value for each key**.

Use case: a topic where each key represents entity state (user preferences, account balances, feature flags). After compaction, the topic represents the current state of all known entities — a **compact log**. A consumer starting from offset 0 replays the entire state, not just recent changes.

### How Compaction Works

Each log segment is classified as "clean" (already compacted) or "dirty" (written since last compaction). The log cleaner (background thread) selects dirty segments, builds an in-memory offset map of key → latest offset, then writes a new segment keeping only the latest offset for each key.

```
Before compaction:
offset 0: key=A value=1
offset 1: key=B value=10
offset 2: key=A value=2    ← replaces offset 0
offset 3: key=C value=100
offset 4: key=B value=11   ← replaces offset 1
offset 5: key=A value=3    ← replaces offset 2

After compaction:
offset 3: key=C value=100
offset 4: key=B value=11
offset 5: key=A value=3
```

Offsets 0, 1, 2 are gone. Offset 3 is preserved because it's the only record for key=C. Consumers do not receive gaps — they simply see the surviving offsets.

### Tombstones

A **tombstone** is a record with a non-null key and a **null value**. It signals "delete this key." After compaction, the tombstone itself survives for `delete.retention.ms` (default 24 hours), allowing consumers to see the deletion. After that period, the compaction process removes the tombstone entirely.

```
Before second compaction round:
offset 5: key=A value=3
offset 6: key=A value=null  ← tombstone, produced to delete key=A

After delete.retention.ms passes, second compaction:
(key=A is gone entirely)
```

**Critical**: if you produce a tombstone for a key that was never written to this topic, nothing happens. If you have a consumer that started *after* the tombstone was produced and before `delete.retention.ms` elapsed, it sees the tombstone and can act on it. If it starts after the tombstone is purged, it simply never sees key=A.

### Compaction Configuration

```properties
# Topic-level
log.cleanup.policy=compact
log.retention.bytes=-1       # retention by size disabled (let compaction handle it)
log.segment.bytes=1073741824 # 1GB segments
log.min.cleanable.dirty.ratio=0.5  # compact when dirty/total > 50%
log.delete.retention.ms=86400000   # 24 hours for tombstones
log.min.compaction.lag.ms=0        # start compacting immediately
```

You can combine both policies: `cleanup.policy=compact,delete`. Records older than retention time are deleted; newer records are compacted.

---

## Replication: How Followers Sync

Followers do not receive pushed data. They actively **fetch** from the leader, exactly like a consumer. Each follower issues `FetchRequest` with its current offset. The leader sends back records from that offset.

```
Follower FetchRequest: partition=0, offset=1000, maxBytes=1MB
Leader sends: records[1000..1142], highWatermark=1142
```

The **high watermark** (HW) is the highest offset that all ISR members have replicated. The leader only advances the HW after all ISR members confirm they've written that offset. Consumers can only read up to the HW — they cannot read uncommitted records.

```
Leader log end offset: 1200
ISR member offsets:    broker-1=1200, broker-2=1195, broker-3=1200
High watermark:        1195  (minimum of ISR)
Consumer can read up to: 1195
```

When broker-2 catches up to 1200, the HW advances to 1200 and consumers can read the remaining 5 records.

---

## Tiered Storage

For long retention (90 days, 1 year), storing everything on local broker disks is prohibitively expensive. **Tiered storage** offloads sealed log segments to object storage (S3, GCS, Azure Blob) while keeping recent segments local.

```
Local tier (broker disk, ~24h):
  segment [now-24h ... now]  ← hot, low latency

Remote tier (S3, indefinite):
  segment [day-1 ... now-24h]  ← cold, higher latency on first fetch
```

The broker transparently fetches remote segments when a consumer requests old offsets. The consumer has no idea which tier data came from.

Kafka 3.6+ has tiered storage as an early-access feature. Strimzi supports it via `tieredStorage` configuration in the `Kafka` CR.

```yaml
# Strimzi tiered storage config
spec:
  kafka:
    tieredStorage:
      type: custom
      remoteStorageManager:
        className: io.aiven.kafka.tieredstorage.RemoteStorageManager
        classpath: /opt/kafka/plugins/*
        config:
          storage.backend.class: io.aiven.kafka.tieredstorage.storage.s3.S3Storage
          storage.s3.bucket.name: my-kafka-tiered
```

**When to use it**: When your retention requirement exceeds what's economic to store locally. The sweet spot is event sourcing patterns where consumers occasionally need to replay months of history.

---

## Key Takeaways

- Preferred replica election keeps partition leadership balanced. Enable `auto.leader.rebalance.enable=true` or trigger manually after broker recovery.
- Log compaction keeps last-value-per-key. Use it for changelog/state topics. Tombstones (null values) delete keys after `delete.retention.ms`.
- Followers actively fetch from the leader. The high watermark is the commit boundary — consumers see only committed records.
- Tiered storage moves cold segments to object storage. Use for long retention without scaling broker disk.

---

## Debugging Partitioning and Replication

| Symptom | Likely cause | Fix |
|---------|-------------|-----|
| All partition leaders on one broker | Preferred replica election not running; `auto.leader.rebalance.enable=false` or was recently disabled | Run `kafka-leader-election.sh --election-type PREFERRED --all-topic-partitions` |
| Log compaction not making progress | Topic's dirty ratio below `log.min.cleanable.dirty.ratio`; log cleaner disabled or thread count too low | Lower `log.min.cleanable.dirty.ratio` to 0.1; increase `log.cleaner.threads` on the broker |
| Tombstone records visible far longer than expected | Consumer replaying topic before `delete.retention.ms` elapsed; `delete.retention.ms` set too high | Tune `log.delete.retention.ms` per topic; alert consumers to handle tombstones before purge window |
| Consumers reading stale data (HWM not advancing) | An ISR follower is lagging and preventing HWM advancement on the leader | Check which replica is lagging via `--describe --under-replicated-partitions`; fix disk I/O or network issue on that broker |
| Tiered storage fetch latency spike | Consumer reading cold offsets not in local disk; first fetch requires remote tier (S3) | Expected on first remote fetch (cache miss); warm up with a prefetch pattern or accept cold read latency for archival access |
| Preferred replica not restored after broker recovery | `auto.leader.rebalance.enable=false` or rebalance schedule not yet triggered | Trigger manually: `kafka-leader-election.sh --election-type PREFERRED --all-topic-partitions` |
| Partition offline despite other brokers running | ISR is empty and `unclean.leader.election.enable=false` refusing to elect an out-of-sync replica | Bring back the last known ISR member; if data loss is acceptable, temporarily set `unclean.leader.election.enable=true` |

### Diagnose each

```bash
# Check for partition leadership imbalance
kafka-topics.sh --bootstrap-server :9092 --describe --topics-with-overrides | \
  grep -v "Leader == Preferred"

# Trigger preferred replica election for all partitions
kafka-leader-election.sh \
  --bootstrap-server :9092 \
  --election-type PREFERRED \
  --all-topic-partitions

# Inspect log compaction state for a topic
kafka-log-dirs.sh \
  --bootstrap-server :9092 \
  --topic-list events \
  --describe | grep -E "size|offsetLag"

# Check under-replicated partitions
kafka-topics.sh --bootstrap-server :9092 \
  --describe --under-replicated-partitions
```

---

## Checkpoint

You're ready for the next module when you can, without looking anything up:

1. Explain preferred replica election: what it means, when it happens automatically, and how to trigger it manually.
2. Describe what log compaction retains and what it removes from a partition log; explain when a tombstone is finally purged.
3. Define high watermark. Explain why consumers cannot read beyond it even when the leader has newer records.
4. State the difference between `cleanup.policy=delete` and `cleanup.policy=compact`, and explain when combining both is useful.
5. Explain how Kafka follower replication works at the protocol level: who initiates the fetch, what the leader returns, and what `highWatermark` advances on.
6. State what tiered storage does to sealed segments and name the trade-off vs. keeping everything on local broker disk.
7. Explain what happens to partition availability when ISR is empty and `unclean.leader.election.enable=false` is set.

➡ Module 05 — Kafka Streams: KStream, KTable, state stores, and interactive queries.
