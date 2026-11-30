# Solution: Schema Evolution BACKWARD Compatibility

## Step 1: Get the current v1 schema

```bash
kubectl exec -it kafka-client -n dojo-kafka -- \
  curl http://schema-registry-svc:8081/subjects/orders-value/versions/latest
```

The v1 schema fields: `order_id`, `user_id`, `amount_paise`, `currency`.

## Step 2: Check compatibility before registering

Always test before registering to avoid rejected schema errors in CI:

```bash
kubectl exec -it kafka-client -n dojo-kafka -- curl -X POST \
  http://schema-registry-svc:8081/compatibility/subjects/orders-value/versions/latest \
  -H "Content-Type: application/vnd.schemaregistry.v1+json" \
  -d '{
    "schema": "{\"type\":\"record\",\"name\":\"Order\",\"namespace\":\"com.example.events\",\"fields\":[{\"name\":\"order_id\",\"type\":\"string\"},{\"name\":\"user_id\",\"type\":\"string\"},{\"name\":\"amount_paise\",\"type\":\"long\"},{\"name\":\"currency\",\"type\":\"string\"},{\"name\":\"discount_paise\",\"type\":[\"null\",\"long\"],\"default\":null}]}"
  }'
```

Expected: `{"is_compatible":true}`

## Step 3: Register the v2 schema

```bash
kubectl exec -it kafka-client -n dojo-kafka -- curl -X POST \
  http://schema-registry-svc:8081/subjects/orders-value/versions \
  -H "Content-Type: application/vnd.schemaregistry.v1+json" \
  -d '{
    "schema": "{\"type\":\"record\",\"name\":\"Order\",\"namespace\":\"com.example.events\",\"fields\":[{\"name\":\"order_id\",\"type\":\"string\"},{\"name\":\"user_id\",\"type\":\"string\"},{\"name\":\"amount_paise\",\"type\":\"long\"},{\"name\":\"currency\",\"type\":\"string\"},{\"name\":\"discount_paise\",\"type\":[\"null\",\"long\"],\"default\":null}]}"
  }'
```

Expected response: `{"id":2}` (or whichever ID the registry assigns).

## Step 4: Verify the new version exists

```bash
kubectl exec -it kafka-client -n dojo-kafka -- \
  curl http://schema-registry-svc:8081/subjects/orders-value/versions
# Expected: [1,2]
```

## Step 5: Run verify.sh

```bash
./verify.sh
```

## Why the Schema Change Is BACKWARD Compatible

**BACKWARD means: the new schema (v2) can read data written by the old schema (v1).**

Old data records don't have the `discount_paise` field. When a v2 Avro reader encounters a record without `discount_paise`:
- It looks up the field's default value: `null`
- It returns `null` for `discount_paise` on that record

This works because:
1. The field type is a union `["null", "long"]` — `null` is a valid value.
2. The field has `"default": null` — Avro uses this when the field is absent.

**What would break BACKWARD compatibility:**
- Adding `{"name": "discount_paise", "type": "long"}` (required, no default) — old records don't have it, v2 reader fails.
- Changing `amount_paise` from `long` to `string` — type mismatch, v2 reader fails on old data.
- Renaming a field — Avro treats rename as delete+add; old data doesn't have the new name.
