# Schema Evolution: BACKWARD Compatibility

## Context

Your team maintains an Avro schema for the `orders` topic. The current schema (v1) has four fields: `order_id`, `user_id`, `amount_paise`, `currency`. The product team wants to add a `discount_paise` field for a new promotions feature.

The registry is configured for BACKWARD compatibility — new schemas must be able to read data written by old schemas. You must add the field in a way that satisfies this constraint.

## Environment

After `setup.sh`:
- Schema Registry: `http://schema-registry-svc:8081` (in `dojo-kafka` namespace)
- Subject: `orders-value`
- Current version: v1 (registered automatically by setup.sh)
- Compatibility mode: `BACKWARD`
- Client pod: `kafka-client` in `dojo-kafka` namespace

## Mission

1. Retrieve the current v1 schema from the registry.
2. Add a `discount_paise` field that is nullable (`["null", "long"]`) with default `null`.
3. Register the new schema version via the Schema Registry REST API.
4. Confirm the registry accepted it (HTTP 200 with a schema ID).
5. Run `verify.sh` to get the flag.

## Schema Registry REST API

```bash
# Get current schema (from kafka-client pod or externally via kubectl port-forward)
curl http://schema-registry-svc:8081/subjects/orders-value/versions/latest

# Check compatibility BEFORE registering
curl -X POST http://schema-registry-svc:8081/compatibility/subjects/orders-value/versions/latest \
  -H "Content-Type: application/vnd.schemaregistry.v1+json" \
  -d '{"schema": "<escaped-json-schema>"}'

# Register new version
curl -X POST http://schema-registry-svc:8081/subjects/orders-value/versions \
  -H "Content-Type: application/vnd.schemaregistry.v1+json" \
  -d '{"schema": "<escaped-json-schema>"}'
```

## Why This Matters

BACKWARD compatibility means: *can the new schema read data written by the old schema?*

Data written with v1 does not have `discount_paise`. A v2 reader that receives a v1 record must still be able to deserialize it. This works only if the new field has a default value — when `discount_paise` is absent in the binary data, Avro uses the default (`null`).

If you add a required field (no default), the v2 reader fails on old data. The registry's compatibility check prevents this mistake before it reaches production.

## Useful: Access Schema Registry from the kafka-client pod

```bash
kubectl exec -it kafka-client -n dojo-kafka -- bash
# Then:
curl http://schema-registry-svc:8081/subjects
curl http://schema-registry-svc:8081/subjects/orders-value/versions/latest
```
