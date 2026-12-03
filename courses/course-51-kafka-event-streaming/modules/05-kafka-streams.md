# Kafka Streams: KStream, KTable, State Stores, Windowing, Interactive Queries

> **Module 05 · Course 51** — Kafka Streams is a client-side library (no separate cluster needed) that turns Kafka into a stateful stream processing platform. This module covers the core abstractions, the RocksDB-backed state stores, windowing semantics, and how to expose state via interactive queries for real-time lookups without additional infrastructure.

---

## Why Kafka Streams

Flink, Spark Streaming, Samza — there are many stream processing frameworks. Kafka Streams is different:

- **No separate cluster**: it runs inside your Java/Kotlin application as a library.
- **Exactly-once semantics**: built on Kafka's transaction API. Each processing + commit is atomic.
- **State stores backed by Kafka**: local RocksDB + a Kafka changelog topic. If a node dies, the state is rebuilt from the changelog.
- **Elastic scaling**: add more instances and Kafka Streams rebalances the state stores automatically.

The price: JVM only. If you need Python or Go stream processing, Kafka Streams isn't the tool.

---

## KStream vs KTable

```java
StreamsBuilder builder = new StreamsBuilder();

// KStream: infinite stream of events, no concept of "current state"
KStream<String, Order> orders = builder.stream("orders");

// KTable: changelog stream — each record is an UPDATE to a key's value
// At any point in time, the KTable represents the "current state" of each key
KTable<String, UserProfile> users = builder.table("user-profiles");
```

The difference is semantic, not structural — both read from Kafka topics. A KTable interprets records as upserts: each new record for a key replaces the previous value. A KStream interprets every record as an independent event.

**When to use each:**

| Abstraction | Use when |
|-------------|---------|
| KStream | Each event is independent (clicks, orders, sensor readings) |
| KTable | Topic represents entity state (users, inventory, prices) |

### Stream-Table Join

```java
// Enrich each order with the user's profile at event time
KStream<String, EnrichedOrder> enriched = orders.join(
    users,
    (order, userProfile) -> new EnrichedOrder(order, userProfile),
    Joined.with(Serdes.String(), orderSerde, userProfileSerde)
);
```

The join is a **foreign-key lookup** into the KTable's state store. Each order event triggers a lookup of the user profile by user ID. This is a point-in-time join — if the user profile changes after the event, the enriched record still uses the profile value at the time of the event.

---

## State Stores

State stores are the memory of a Kafka Streams application. They're backed by **RocksDB** (a high-performance LSM-tree key-value store embedded in the application) with a **changelog topic** in Kafka for durability.

```java
// Explicit state store for custom use
StoreBuilder<KeyValueStore<String, Long>> storeBuilder =
    Stores.keyValueStoreBuilder(
        Stores.persistentKeyValueStore("order-counts"),
        Serdes.String(),
        Serdes.Long()
    );
builder.addStateStore(storeBuilder);

// In a Transformer/Processor:
KeyValueStore<String, Long> store = context.getStateStore("order-counts");
Long currentCount = store.get(key);
store.put(key, currentCount == null ? 1L : currentCount + 1L);
```

The changelog topic is named `{application.id}-{store-name}-changelog`. Every `store.put()` produces a record to this topic. On restart, the state is rebuilt by replaying the changelog.

**Standby replicas**: set `num.standby.replicas=1` to keep a hot standby of each state store on another instance. When the primary fails, the standby takes over in seconds instead of replaying the full changelog.

---

## Windowing

Windowing aggregates events that fall within a time boundary. Kafka Streams supports four window types:

### Tumbling Windows

Non-overlapping, fixed-size windows.

```java
KTable<Windowed<String>, Long> orderCounts = orders
    .groupByKey()
    .windowedBy(TimeWindows.ofSizeWithNoGrace(Duration.ofMinutes(5)))
    .count();

// Windows: [0:00-5:00], [5:00-10:00], [10:00-15:00], ...
// Each event falls in exactly ONE window
```

### Hopping Windows

Fixed-size windows that overlap. Each event appears in multiple windows.

```java
.windowedBy(TimeWindows.ofSizeAndGrace(Duration.ofMinutes(10), Duration.ofSeconds(30))
    .advanceBy(Duration.ofMinutes(5)))
// Window size=10m, hop=5m
// Event at t=7:00 appears in [0:00-10:00] and [5:00-15:00]
```

### Session Windows

Dynamic size, grouped by activity gaps. A session closes after a period of inactivity.

```java
.windowedBy(SessionWindows.ofInactivityGapWithNoGrace(Duration.ofMinutes(30)))
// If a user has events at t=1, t=5, t=35, t=36:
// Session 1: [t=1 to t=5]  (gap closes after 30 min inactivity)
// Session 2: [t=35 to t=36]
```

### Sliding Windows

A continuous window that slides with every event. Used for running averages.

```java
.windowedBy(SlidingWindows.ofTimeDifferenceWithNoGrace(Duration.ofMinutes(5)))
// For each event E, includes all events within 5 minutes before or after E
```

### Grace Period

Late-arriving events (network delays, mobile apps) arrive after their window has "passed." Without a grace period, they're dropped. With a grace period, Kafka Streams keeps the window open and emits updated results:

```java
TimeWindows.ofSizeWithNoGrace(Duration.ofMinutes(5))
// vs
TimeWindows.ofSizeAndGrace(Duration.ofMinutes(5), Duration.ofSeconds(30))
// Accept events up to 30 seconds late
```

---

## Interactive Queries

State stores are normally private to each Kafka Streams instance. **Interactive Queries** expose them via a queryable interface, turning your Kafka Streams app into a queryable service.

```java
// Expose a named store for querying
KeyValueIterator<String, Long> all = streams
    .store(StoreQueryParameters.fromNameAndType(
        "order-counts",
        QueryableStoreTypes.keyValueStore()
    ))
    .all();

// Or a specific key
Long count = streams
    .store(StoreQueryParameters.fromNameAndType(
        "order-counts",
        QueryableStoreTypes.keyValueStore()
    ))
    .get("user-123");
```

Since each partition's state is owned by a specific instance, your application must route queries to the correct instance:

```java
// Find which host owns the state for a given key
KeyQueryMetadata metadata = streams.queryMetadataForKey(
    "order-counts", "user-123", Serdes.String().serializer()
);
// metadata.activeHost() gives you host:port of the instance that owns that key
// Your API layer proxies the request there
```

This is how you build real-time lookup services without Redis — the Kafka Streams app IS the cache, fed directly from the event stream, with no synchronization lag.

---

## Exactly-Once in Kafka Streams

```java
props.put(StreamsConfig.PROCESSING_GUARANTEE_CONFIG, StreamsConfig.EXACTLY_ONCE_V2);
```

With `exactly_once_v2` (requires Kafka 2.5+), each processing iteration — read from input partition, process, write to output partition, commit offsets — is wrapped in a Kafka transaction. If the application crashes mid-batch, the transaction aborts and the input offsets are not committed. On restart, the same records are reprocessed, the state store is consistent, and the output is not duplicated.

The "V2" (EOS V2) uses one transaction per task instead of one per input partition, reducing the transaction coordinator load significantly in high-parallelism applications.

---

## Key Takeaways

- KStream = event stream. KTable = current state keyed by entity.
- State stores are RocksDB + changelog topic. Set `num.standby.replicas=1` for fast failover.
- Tumbling windows for period aggregations. Session windows for user activity. Add grace periods for late data.
- Interactive Queries expose state stores as queryable services. Your app routes queries to the correct Streams instance.
- Use `EXACTLY_ONCE_V2` for end-to-end exactly-once. It wraps read+process+commit in a Kafka transaction.

---

## Debugging Kafka Streams

| Symptom | Likely cause | Fix |
|---------|-------------|-----|
| Application takes minutes to restart (state rebuild) | No standby replicas; full changelog replay required | Set `num.standby.replicas=1`; reduces recovery to seconds |
| KTable stream-table join returning nulls | Input KTable has not received the join key yet when the KStream event arrives | Use a `leftJoin` if null results are acceptable; ensure the KTable topic is populated before the stream starts processing |
| Window aggregation silently dropping late events | No grace period on the window; events arrive after window close | Add `.withGrace(Duration.ofSeconds(30))` to the window definition |
| Interactive query returning stale data | Query routed to standby replica or state store not yet rebuilt | Use `StoreQueryParameters.includeStaleStores(false)` to enforce active-store-only reads |
| `TaskCorruptedException` on restart | Local RocksDB state corrupted (crash during write) | Kafka Streams automatically wipes and rebuilds from changelog; ensure changelog topic has sufficient retention |
| Exactly-once transaction aborting frequently | Producer epoch being fenced (zombie producer from previous instance) | Ensure each Streams instance has a unique `application.id` and stable persistent storage; avoid running two instances with the same application.id simultaneously |
| RocksDB disk exhaustion on state store node | State store growing unbounded; no TTL on aggregation | Add a punctuator to expire old keys; use `Stores.persistentWindowStore` with `retentionPeriod` for windowed stores |

### Diagnose each

```bash
# Check Kafka Streams application thread state and task assignments
# (exposed via JMX or the REST endpoint if kafka-streams-query is configured)

# State store checkpoint files — check last committed offset
ls -la /tmp/kafka-streams/<application-id>/<task-id>/
cat /tmp/kafka-streams/<application-id>/<task-id>/.checkpoint

# Lag on the changelog topic (how far behind the state store is)
kafka-consumer-groups.sh \
  --bootstrap-server :9092 \
  --describe \
  --group <application-id>
# Look for topics ending in -changelog
```

---

## Checkpoint

You're ready for the next module when you can, without looking anything up:

1. Distinguish KStream from KTable: what does each assume about two records arriving with the same key?
2. Explain how state stores achieve durability in Kafka Streams — name the two storage components and what happens on application restart.
3. State what `num.standby.replicas=1` configures and why it matters during task reassignment after a node failure.
4. Describe tumbling, hopping, and session windows in one sentence each; give a one-line use case for each type.
5. Explain what a grace period on a window does; state what happens to a record that arrives after the grace period expires.
6. Explain how Interactive Queries expose state store data and why a query must be routed to the specific Streams instance that owns the partition.
7. State what `EXACTLY_ONCE_V2` wraps in a Kafka transaction and explain the improvement over V1 (EOS) in terms of transaction coordinator load.
8. Name two Kafka Streams operations (DSL methods) that require an underlying state store to function.

➡ Module 06 — Kafka Connect: connectors, converters, SMTs, and exactly-once delivery.
