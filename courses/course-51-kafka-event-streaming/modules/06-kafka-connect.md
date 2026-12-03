# Kafka Connect: Connectors, Converters, Transforms, and Exactly-Once

> **Module 06 · Course 51** — Kafka Connect is the integration layer between Kafka and the rest of your data infrastructure. It manages long-running data pipelines (databases ↔ Kafka ↔ data warehouses) without you writing producer/consumer boilerplate. This module covers how the framework works, what can go wrong, and how to achieve exactly-once delivery in Connect.

---

## Connect Architecture

Kafka Connect runs as a cluster of **Worker** processes. Workers are JVM processes that host **Connectors** (configuration objects) and the **Tasks** that do the actual work.

```
                         Kafka Connect Worker Cluster
                    ┌───────────────────────────────────┐
                    │  Worker-1          Worker-2         │
                    │  ┌──────────────┐ ┌──────────────┐ │
                    │  │SourceTask-0  │ │SourceTask-1  │ │
                    │  │SinkTask-2    │ │SinkTask-3    │ │
                    │  └──────────────┘ └──────────────┘ │
                    └───────────────────────────────────┘
                              │              │
                         Kafka Broker Cluster
```

**Connector**: the top-level unit. Defines the type (source or sink), the plugin class, and configuration. A connector generates one or more tasks.

**Task**: the unit of execution. Each task runs in a worker thread, handling a subset of the work (e.g., one table from a database, one S3 partition).

**Workers** are stateless across restarts — all state is stored in Kafka's internal topics:
- `connect-configs`: connector and task configurations.
- `connect-offsets`: source offsets (what position in the source the task has read to).
- `connect-status`: connector and task health state.

---

## Source vs Sink Connectors

**Source connector**: reads from an external system, writes to Kafka.

```json
{
  "name": "postgres-source",
  "config": {
    "connector.class": "io.debezium.connector.postgresql.PostgresConnector",
    "database.hostname": "postgres",
    "database.port": "5432",
    "database.user": "debezium",
    "database.password": "password",
    "database.dbname": "app",
    "table.include.list": "public.orders",
    "plugin.name": "pgoutput",
    "topic.prefix": "db"
  }
}
```

**Sink connector**: reads from Kafka, writes to an external system.

```json
{
  "name": "s3-sink",
  "config": {
    "connector.class": "io.confluent.connect.s3.S3SinkConnector",
    "tasks.max": "4",
    "topics": "orders",
    "s3.region": "ap-south-1",
    "s3.bucket.name": "my-event-archive",
    "flush.size": "1000",
    "rotate.interval.ms": "60000",
    "storage.class": "io.confluent.connect.s3.storage.S3Storage",
    "format.class": "io.confluent.connect.s3.format.parquet.ParquetFormat"
  }
}
```

---

## Converters and the Wire Format

Converters handle the serialization between Connect's internal `SourceRecord`/`SinkRecord` format and the bytes in Kafka topics. The converter is configured at the worker level (default for all connectors) or overridden per connector.

```properties
# Worker-level defaults
key.converter=org.apache.kafka.connect.storage.StringConverter
value.converter=io.confluent.connect.avro.AvroConverter
value.converter.schema.registry.url=http://schema-registry:8081
```

**Common converters:**

| Converter | Use when |
|-----------|---------|
| `JsonConverter` | JSON payloads, schema embedded or not |
| `AvroConverter` | Avro with Schema Registry (schema ID in bytes 1-4) |
| `ProtobufConverter` | Protobuf with Schema Registry |
| `StringConverter` | Plain text, CSV |
| `ByteArrayConverter` | Passthrough raw bytes |

**The common trap**: `JsonConverter` with `schemas.enable=true` wraps your payload in a Connect envelope `{"schema": {...}, "payload": {...}}`. Downstream consumers see this wrapper. If you want clean JSON, set `schemas.enable=false`.

---

## Single Message Transforms (SMT)

SMTs allow lightweight per-record transformations without writing a custom connector. They form a chain:

```json
{
  "transforms": "addMetadata,maskPII",
  "transforms.addMetadata.type": "org.apache.kafka.connect.transforms.InsertField$Value",
  "transforms.addMetadata.static.field": "source",
  "transforms.addMetadata.static.value": "orders-db",
  "transforms.maskPII.type": "org.apache.kafka.connect.transforms.MaskField$Value",
  "transforms.maskPII.fields": "credit_card_number,ssn"
}
```

**Common built-in SMTs:**

| SMT | Use |
|-----|-----|
| `InsertField` | Add a static or metadata field |
| `ReplaceField` | Rename, include, or exclude fields |
| `MaskField` | Null-out sensitive fields |
| `ExtractField` | Promote a nested field to the top level |
| `TimestampConverter` | Convert timestamp formats |
| `RegexRouter` | Rename the destination topic via regex |
| `Flatten` | Flatten nested structs to dot-notation |

SMTs are not for complex logic (joins, aggregations). For that, use Kafka Streams or Flink. SMTs only see one record at a time.

---

## Exactly-Once with Kafka Connect

By default, Connect provides **at-least-once** delivery. A worker crash after writing to Kafka but before committing offsets causes re-delivery on restart.

For **sink connectors**, exactly-once requires the sink to support idempotent writes (most databases do via upsert). Configure `exactly.once.support=required` per connector.

For **source connectors**, exactly-once is harder and was introduced in Kafka 3.3. When enabled, the Connect worker wraps each batch in a Kafka transaction:

1. Source task reads from external system (e.g., Debezium reads Postgres WAL).
2. Worker opens a Kafka transaction.
3. Task writes records to Kafka.
4. Worker commits the source offset as part of the same transaction (to `connect-offsets`).
5. Transaction commits atomically.

If the worker crashes between steps 3 and 5, the transaction aborts. On restart, the task re-reads from the last committed offset and reprocesses — but since the transaction aborted, nothing was written to the output topic. Net result: exactly-once from source to Kafka.

```properties
# Kafka Connect worker configuration for source EOS
exactly.once.source.support=enabled
# Requires Kafka broker >= 2.5 for transactions
# Requires unique source connector names across the cluster
```

---

## Scaling and Rebalancing

Connect tasks are rebalanced across workers when:
- A worker joins or leaves the cluster.
- A connector is added or its task count changes.
- A worker fails (all its tasks are reassigned).

Connect uses its own **Connect rebalance protocol** (similar to consumer groups). During rebalance, all tasks stop and are reassigned. With `scheduled.rebalance.max.delay.ms` (default 5 minutes), if a worker leaves temporarily, its tasks wait for it to return before reassigning — avoiding unnecessary rebalances for brief restarts.

---

## Key Takeaways

- Connect workers are stateless; all state lives in `connect-configs`, `connect-offsets`, `connect-status` topics.
- Source connectors write to Kafka; sink connectors read from Kafka. Each generates tasks that do the actual I/O.
- Converters control serialization. `JsonConverter` with `schemas.enable=true` wraps payloads in a Connect envelope — usually not what downstream consumers want.
- SMTs handle per-record transforms inline. Keep them lightweight; use Kafka Streams for logic.
- Source EOS (Kafka 3.3+) wraps offset commit + produce in a Kafka transaction. Sink EOS requires idempotent writes in the target system.

---

## Debugging Kafka Connect

| Symptom | Likely cause | Fix |
|---------|-------------|-----|
| Connector stuck in `FAILED` state | Task threw an unhandled exception | `GET /connectors/<name>/status` for the error message; fix root cause, then `POST /connectors/<name>/restart` |
| Source task re-reading records after restart | Offset not committed before crash; at-least-once delivery | Expected with default config; enable source EOS (Kafka 3.3+) if idempotent downstream processing is not possible |
| `JsonConverter` output has unexpected `schema` + `payload` wrapper | `schemas.enable=true` is the default | Set `value.converter.schemas.enable=false` for clean JSON output |
| SMT silently dropping fields | `ReplaceField` with `include` whitelist not listing all needed fields | Test SMT chain with `debugexporter` on a local Collector; list exact fields in `include` |
| Connect worker OOMing | Too many tasks or large in-memory buffers on a single worker | Add worker nodes; reduce `tasks.max` per connector; tune JVM heap (`KAFKA_HEAP_OPTS`) |
| Debezium connector not capturing schema changes | `include.schema.changes=false` or DDL not in WAL | Enable `include.schema.changes=true`; ensure the Postgres replication slot is active and WAL level is `logical` |
| Source EOS offset not committing | `transactional.id` collision between Connect workers | Ensure unique connector names across the cluster; check `exactly.once.source.support=enabled` on the worker config |

### Diagnose each

```bash
# Connector status — always check this first
curl http://connect:8083/connectors/postgres-source/status | jq .

# List all connectors and their states
curl http://connect:8083/connectors?expand=status | \
  jq '.[] | {name: .status.name, state: .status.connector.state}'

# Restart a failed connector
curl -X POST http://connect:8083/connectors/postgres-source/restart

# Check Connect worker logs for task-level errors
kubectl logs -n kafka deploy/kafka-connect | grep -iE "error|exception|failed"
```

---

## Checkpoint

You're ready for the next module when you can, without looking anything up:

1. Explain the relationship between a Connector and its Tasks; state where connector configuration and offsets persist when workers restart.
2. Name the three internal Kafka topics that Connect uses and state what each one stores.
3. State what `JsonConverter` with `schemas.enable=true` wraps your payload in, and name the downstream symptom when consumers expect clean JSON.
4. Describe the SMT chain execution order and name two built-in SMTs with their specific use cases.
5. Explain source EOS in Connect (introduced in 3.3+): what is included in the same Kafka transaction as the produced records?
6. State what happens to a Connect worker's tasks when that worker crashes, and what `scheduled.rebalance.max.delay.ms` prevents.
7. State the difference between achieving exactly-once in a source connector versus a sink connector.

➡ Module 07 — Schema Registry and Avro: schema evolution, compatibility modes, and subject naming.
