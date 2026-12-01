# Schema Registry & Avro: Schema Evolution and Compatibility Modes

> **Module 07 · Course 51** — Raw bytes in Kafka are opaque. Without a contract on the shape of data, any change to a producer breaks all consumers simultaneously. Schema Registry + Avro solves this with versioned, centrally-managed schemas and compatibility guarantees enforced at produce time.

---

## The Problem: Schema Drift

Consider a producer writing JSON without a schema:

```json
{"user_id": "u-123", "amount": 1500, "currency": "INR"}
```

Six months later, a developer renames `amount` to `amount_paise`. Every consumer that reads `amount` silently starts returning 0 (or null, or throws, depending on the library). There is no central enforcement point that says "this change breaks existing consumers."

Schema Registry is that enforcement point.

---

## Avro Binary Format and the Schema Registry Wire Format

**Avro** is a row-based binary serialization format. It requires the schema to deserialize — unlike JSON (self-describing) or Protobuf (compiled codegen), Avro schemas are not embedded in the message itself.

The Schema Registry **wire format** embeds a schema ID in every message:

```
Byte 0:    Magic byte (0x00) — identifies Schema Registry format
Bytes 1-4: Schema ID (big-endian int32) — ID registered in Schema Registry
Bytes 5+:  Avro-encoded payload
```

The consumer reads bytes 1-4, fetches the schema from the registry (cached locally), and deserializes bytes 5+. The schema is fetched once and cached — no per-message HTTP call.

```java
// Producer serialization
props.put("value.serializer", "io.confluent.kafka.serializers.KafkaAvroSerializer");
props.put("schema.registry.url", "http://schema-registry:8081");

// The serializer:
// 1. Registers the schema (or looks up existing ID)
// 2. Writes magic byte + schema ID + avro bytes
```

---

## Schema Evolution Basics

An Avro schema for an order event:

```json
{
  "type": "record",
  "name": "Order",
  "namespace": "com.example.events",
  "fields": [
    {"name": "order_id", "type": "string"},
    {"name": "user_id", "type": "string"},
    {"name": "amount_paise", "type": "long"},
    {"name": "currency", "type": "string"}
  ]
}
```

You want to add a `discount_paise` field. How you define the new field determines whether old readers can still read messages written with the new schema.

```json
{
  "name": "discount_paise",
  "type": ["null", "long"],    // union type: null OR long
  "default": null              // default for readers that don't have this field
}
```

By making the field nullable with a default, old consumers (that don't know about `discount_paise`) simply see `null` for it. New consumers see the actual value. This is a backward-compatible evolution.

---

## Compatibility Modes

Schema Registry enforces compatibility checks before accepting a new schema version.

| Mode | Rule | Meaning |
|------|------|---------|
| `BACKWARD` (default) | New schema can read data written by OLD schema | Old producers keep working; new consumers can read old + new data |
| `FORWARD` | Old schema can read data written by NEW schema | New producers can write; old consumers can still read |
| `FULL` | BACKWARD + FORWARD | Both old and new readers/writers work |
| `BACKWARD_TRANSITIVE` | New schema can read data from ALL previous versions | Safe for log replay from beginning of time |
| `FORWARD_TRANSITIVE` | All previous schemas can read data from new schema | Old consumers at any version still work |
| `FULL_TRANSITIVE` | All-in: any version reads any version | Most restrictive, most safe |
| `NONE` | No compatibility checks | Dangerous; schema drift allowed |

**BACKWARD is the most common production default.** It protects consumers: you can always deploy a new consumer before deploying a new producer.

### BACKWARD Rules

Under BACKWARD, a new schema version can:
- **Add optional fields** (with a default value). ✓
- **Remove fields** (old readers just ignore the removed field). ✓

A new schema version cannot (under BACKWARD):
- Add a required field (no default). ✗ — Old data doesn't have it; new readers can't deserialize.
- Change a field's type incompatibly (e.g., `string` → `int`). ✗
- Rename a field (Avro treats rename as delete + add). ✗

---

## Schema Registry REST API

```bash
# Register a schema
curl -X POST http://schema-registry:8081/subjects/orders-value/versions \
  -H "Content-Type: application/vnd.schemaregistry.v1+json" \
  -d '{"schema": "{\"type\":\"record\",\"name\":\"Order\",...}"}'

# List versions
curl http://schema-registry:8081/subjects/orders-value/versions

# Get a specific version
curl http://schema-registry:8081/subjects/orders-value/versions/2

# Check compatibility before registering
curl -X POST http://schema-registry:8081/compatibility/subjects/orders-value/versions/latest \
  -H "Content-Type: application/vnd.schemaregistry.v1+json" \
  -d '{"schema": "..."}'
# Returns: {"is_compatible": true}

# Get current compatibility level
curl http://schema-registry:8081/config/orders-value

# Set per-subject compatibility
curl -X PUT http://schema-registry:8081/config/orders-value \
  -H "Content-Type: application/vnd.schemaregistry.v1+json" \
  -d '{"compatibility": "FULL_TRANSITIVE"}'
```

---

## Subject Naming Strategies

A **subject** is the name under which a schema is registered. The subject determines what the registry checks compatibility against.

| Strategy | Subject name | Use when |
|----------|-------------|---------|
| `TopicNameStrategy` (default) | `{topic}-value` or `{topic}-key` | One schema per topic |
| `RecordNameStrategy` | `{record.namespace}.{record.name}` | Same record type used across multiple topics |
| `TopicRecordNameStrategy` | `{topic}-{record.namespace}.{record.name}` | Multiple record types on same topic, per-topic schemas |

```java
// Producer override
props.put("value.subject.name.strategy",
    "io.confluent.kafka.serializers.subject.RecordNameStrategy");
```

**TopicRecordNameStrategy** is powerful for topics that carry polymorphic events (e.g., an `events` topic that has `OrderCreated`, `OrderShipped`, `OrderCancelled`). Each type has its own subject and evolution history.

---

## Avro vs Protobuf vs JSON Schema

Schema Registry supports all three. The choice depends on:

| Factor | Avro | Protobuf | JSON Schema |
|--------|------|---------|------------|
| Binary efficiency | Excellent | Excellent | Poor (JSON text) |
| Schema evolution | Good | Excellent (field numbers) | Good |
| Language support | JVM-centric | Universal | Universal |
| Generated code | Optional | Required | Optional |
| Ecosystem | Kafka-native | gRPC, broad | Web APIs |

For Kafka-centric data pipelines, Avro is the most common choice. If you're integrating with gRPC services or non-JVM consumers, Protobuf is easier to work with cross-language.

---

## Key Takeaways

- Schema Registry stores versioned schemas. Producers register schemas; consumers fetch by ID from the 5-byte wire format prefix.
- BACKWARD compatibility (default): new schema reads old data. Add fields as optional with defaults; never add required fields or change types incompatibly.
- Use `BACKWARD_TRANSITIVE` or `FULL_TRANSITIVE` for event sourcing patterns where consumers replay from offset 0.
- The REST API lets you check compatibility before deploying (`/compatibility/subjects/{subject}/versions/latest`).
- Subject naming strategy controls what schemas are grouped for compatibility checks. Use `RecordNameStrategy` for reusable record types.
