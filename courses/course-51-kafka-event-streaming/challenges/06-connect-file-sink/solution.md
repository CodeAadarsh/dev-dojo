# Solution: Kafka Connect FileStreamSinkConnector

## Step 1: Verify Connect is running

```bash
kubectl exec -it kafka-client -n dojo-kafka -- \
  curl http://kafka-connect-svc:8083/
```

Should return a JSON object with Connect worker info.

## Step 2: Create the FileStreamSinkConnector

```bash
kubectl exec -it kafka-client -n dojo-kafka -- curl -X POST \
  http://kafka-connect-svc:8083/connectors \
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

Expected response: JSON object with `name: "file-sink-test"` and the config.

## Step 3: Check connector status

```bash
kubectl exec -it kafka-client -n dojo-kafka -- \
  curl http://kafka-connect-svc:8083/connectors/file-sink-test/status
```

Wait until both connector and task show `"state": "RUNNING"`.

## Step 4: Verify file was written

```bash
# Get the Connect pod name
CONNECT_POD=$(kubectl get pod -n dojo-kafka -l app=kafka-connect \
  -o jsonpath='{.items[0].metadata.name}')

# Check the file
kubectl exec $CONNECT_POD -n dojo-kafka -- cat /tmp/sink-output.txt
```

Expected: 20 lines (record-1 through record-20).

## Step 5: Run verify.sh

```bash
./verify.sh
```

## Why This Works

`FileStreamSinkConnector` is a built-in connector. It:
1. Subscribes to the `sink-test` topic via Connect's internal consumer.
2. For each record, writes the value (as a string) followed by a newline to the specified file.
3. Commits offsets after each `offset.flush.interval.ms` (10 seconds in this setup).

The key configuration fields:
- `connector.class`: identifies the plugin class. No plugin download needed — it's bundled with Kafka.
- `topics`: comma-separated list of topics to sink from.
- `file`: the absolute path inside the Connect worker pod. NOT a path on your laptop or the kafka-client pod.

**Common mistake**: specifying a file path and expecting it on the kafka-client pod. The file is written inside the Connect worker pod. Use `kubectl exec` to read it.
