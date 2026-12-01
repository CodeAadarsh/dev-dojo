# Solution: Log Compaction Tombstone

## Step 1: Consume the compacted topic and find the dojo-secret key

```bash
kubectl exec -it kafka-client -n dojo-kafka -- \
  kafka-console-consumer.sh \
    --bootstrap-server kafka-0.kafka-headless.dojo-kafka.svc.cluster.local:9092 \
    --topic entity-state \
    --from-beginning \
    --property print.key=true \
    --property key.separator="=" \
    --timeout-ms 10000 2>/dev/null | grep "^dojo-secret="
```

Output:
```
dojo-secret=KUBE{compaction_tombstone_deleted_key_survives_epoch}
```

## Step 2: Alternative — scan all surviving records

```bash
kubectl exec kafka-client -n dojo-kafka -- \
  kafka-console-consumer.sh \
    --bootstrap-server kafka-0.kafka-headless.dojo-kafka.svc.cluster.local:9092 \
    --topic entity-state \
    --from-beginning \
    --property print.key=true \
    --property key.separator="=" \
    --timeout-ms 10000 2>/dev/null
```

After compaction, you should see:
- `user-1=profile-v2` through `user-10=profile-v2` (old `profile-v1` values compacted away)
- `user-11` through `user-20` may be gone (tombstoned, then tombstones deleted after `delete.retention.ms`)
- `filler-key-N=filler-value-to-trigger-compaction` for N=51..200
- `dojo-secret=KUBE{...}`

## Why Compaction Keeps dojo-secret

Log compaction keeps the **last record for each key**. `dojo-secret` was produced once with the flag value, and no subsequent record was produced for that key. It survives compaction indefinitely.

If we had also produced a tombstone (null value) for `dojo-secret`, it would eventually be deleted after `delete.retention.ms` (100ms in this lab). The tombstone itself would survive for that period, allowing consumers that started before the tombstone expired to see the deletion. After `delete.retention.ms` passes, the tombstone is purged and the key is gone entirely.

## Compaction Timing

Log compaction is a background process. In this lab, the topic is configured with:
- `segment.ms=100`: seal segments every 100ms (creates small sealed segments that are eligible for compaction)
- `min.cleanable.dirty.ratio=0.01`: compact aggressively (1% dirty ratio threshold)
- `min.compaction.lag.ms=0`: no minimum lag before a record can be compacted

If you run the consumer immediately after setup.sh and see duplicate records, wait 10-20 seconds and try again. Compaction runs in the background and may not complete instantly even with aggressive settings.
