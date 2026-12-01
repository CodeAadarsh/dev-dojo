# Solution: Consumer Group Lag to Zero

## Step 1: Confirm the lag exists

```bash
kubectl exec -it kafka-client -n dojo-kafka -- \
  kafka-consumer-groups.sh \
    --bootstrap-server kafka-0.kafka-headless.dojo-kafka.svc.cluster.local:9092 \
    --describe \
    --group dojo-analytics
```

Expected output: all 6 partitions show LAG of ~167 each (1000 messages / 6 partitions ≈ 167).

## Step 2: Consume all messages

```bash
kubectl exec -it kafka-client -n dojo-kafka -- \
  kafka-console-consumer.sh \
    --bootstrap-server kafka-0.kafka-headless.dojo-kafka.svc.cluster.local:9092 \
    --topic dojo-events \
    --group dojo-analytics \
    --from-beginning \
    --max-messages 1000
```

The `--max-messages 1000` flag causes the consumer to exit cleanly after processing 1000 records. On clean exit, `kafka-console-consumer.sh` commits the final offsets.

## Step 3: Verify lag is zero

```bash
kubectl exec -it kafka-client -n dojo-kafka -- \
  kafka-consumer-groups.sh \
    --bootstrap-server kafka-0.kafka-headless.dojo-kafka.svc.cluster.local:9092 \
    --describe \
    --group dojo-analytics
```

All LAG values should be 0.

## Step 4: Run verify.sh

```bash
./verify.sh
```

## Why Each Step Is Correct

**`--group dojo-analytics`**: This registers the consumer under the correct group. Without specifying the group, `kafka-console-consumer.sh` creates a temporary anonymous group and the offsets are not tracked under `dojo-analytics`.

**`--from-beginning`**: The group has no prior committed offsets (it's new). Without `--from-beginning`, the consumer would use the `auto.offset.reset` default (`latest`), which would see no messages since the topic was produced before the consumer was started.

**`--max-messages 1000`**: Forces a graceful exit after consuming all messages. A graceful exit triggers a final `commitSync()`. If you use Ctrl+C, the offsets may not be committed.

**Lag = 0 meaning**: `LOG-END-OFFSET` is the next offset that will be written (i.e., current last message offset + 1). `CURRENT-OFFSET` is the last committed offset + 1 from the consumer group. When both are equal, there is nothing left to consume.
