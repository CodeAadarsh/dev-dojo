# Kafka Connect FileStreamSinkConnector

## Context

You are setting up a data export pipeline. The first integration is a simple file export: messages from the `sink-test` topic should be written line-by-line to `/tmp/sink-output.txt` inside the Connect worker pod. This is a classic use of the built-in `FileStreamSinkConnector`.

## Environment

After `setup.sh`:
- Kafka Connect is deployed as `kafka-connect` Deployment in `dojo-kafka`
- Connect REST API: `http://kafka-connect-svc:8083`
- Topic `sink-test`: 20 messages pre-loaded (each line: `record-N`)
- Client pod: `kafka-client`

## Mission

1. Create a `FileStreamSinkConnector` via the Connect REST API.
2. The connector must write to `/tmp/sink-output.txt` inside the Connect pod.
3. Wait for the connector to complete (all 20 records written).
4. Run `verify.sh` — it will `kubectl exec` into the Connect pod and check the file.

## Connector Configuration

```bash
curl -X POST http://kafka-connect-svc:8083/connectors \
  -H "Content-Type: application/json" \
  -d '{
    "name": "file-sink-test",
    "config": {
      "connector.class": "org.apache.kafka.connect.file.FileStreamSinkConnector",
      "tasks.max": "1",
      "topics": "sink-test",
      "file": "/tmp/sink-output.txt"
    }
  }'
```

## Checking Connector Status

```bash
# From kafka-client pod
curl http://kafka-connect-svc:8083/connectors/file-sink-test/status
```

Expected: `"state": "RUNNING"` for both the connector and task.

## Useful Endpoints

```bash
# List all connectors
curl http://kafka-connect-svc:8083/connectors

# Get connector config
curl http://kafka-connect-svc:8083/connectors/file-sink-test

# List connector plugins
curl http://kafka-connect-svc:8083/connector-plugins

# Delete a connector (if you need to reconfigure)
curl -X DELETE http://kafka-connect-svc:8083/connectors/file-sink-test
```

## Why FileStreamSinkConnector

It's the simplest possible sink — write to a local file. It's built into Kafka Connect and requires no additional plugins. In production, you'd use S3SinkConnector, JdbcSinkConnector, or BigQuerySinkConnector, but the configuration pattern is identical. If you understand how to wire FileStreamSinkConnector, you understand how to wire any sink.
