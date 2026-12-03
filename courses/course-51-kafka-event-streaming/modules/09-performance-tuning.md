# Performance Tuning: Producer/Consumer Throughput, OS Page Cache, JVM GC

> **Module 09 · Course 51** — Kafka's theoretical throughput ceiling is high. Hitting it in practice requires understanding the OS, JVM, and network layers. This module covers the tuning levers that matter — and the common mistakes that cause Kafka clusters to perform at 10% of their capability.

---

## Baseline Mental Model

Kafka's performance profile:
- **Write path**: producer → socket buffer → kernel → page cache → sequential disk append. Throughput bound by network + disk sequential write speed.
- **Read path (cached)**: page cache → kernel → socket. Near-zero disk I/O for hot data.
- **Read path (cold)**: disk → page cache → socket. Bound by disk random read speed if segments are not sequential.
- **Replication**: follower FetchRequest → leader reads from page cache → network. Same cost as a consumer read.

The critical insight: **Kafka is NOT a database**. It does not read back what it just wrote to serve consumers. It writes to disk, the OS puts it in the page cache, consumers read from the page cache. This is why Kafka's read path is so fast — it's reading RAM, not disk, for hot topics.

---

## Broker OS Tuning

### Filesystem

Use `ext4` or `XFS` with `noatime` mount option (don't update file access timestamps on reads):

```bash
# /etc/fstab
/dev/nvme0n1p1  /kafka-data  xfs  defaults,noatime  0 0
```

XFS handles Kafka's sequential I/O pattern better than ext4 at high concurrency. The difference matters when you have hundreds of partitions on one broker.

### Virtual Memory

```bash
# /etc/sysctl.conf
vm.swappiness=1               # Strongly prefer RAM over swap. 0 can cause issues; 1 is safe.
vm.dirty_ratio=80             # Allow up to 80% of memory to be dirty before blocking writes.
vm.dirty_background_ratio=5  # Start background writeback at 5% dirty pages.
```

`vm.swappiness=1` prevents the kernel from swapping out the page cache under memory pressure. If Kafka's page cache gets swapped to disk, every consumer read becomes a disk read — catastrophic latency spike.

### Network

```bash
# Increase socket buffer sizes
net.core.rmem_max=134217728     # 128 MB receive buffer
net.core.wmem_max=134217728     # 128 MB send buffer
net.ipv4.tcp_rmem=4096 65536 134217728
net.ipv4.tcp_wmem=4096 65536 134217728

# Reduce TCP keepalive interval
net.ipv4.tcp_keepalive_time=60
net.ipv4.tcp_keepalive_intvl=10
net.ipv4.tcp_keepalive_probes=3
```

Large socket buffers prevent producer stalls during GC pauses on the broker side.

---

## Broker JVM Tuning

Kafka brokers are JVM applications. G1GC is the recommended collector since Kafka 2.x:

```bash
# /etc/kafka/jvm.options or KAFKA_HEAP_OPTS
export KAFKA_HEAP_OPTS="-Xmx6g -Xms6g"

export KAFKA_JVM_PERFORMANCE_OPTS="
  -server
  -XX:+UseG1GC
  -XX:MaxGCPauseMillis=20
  -XX:InitiatingHeapOccupancyPercent=35
  -XX:G1HeapRegionSize=16m
  -XX:+ExplicitGCInvokesConcurrent
  -XX:+DisableExplicitGC
  -Djava.awt.headless=true
"
```

**Keep the heap small**: Kafka's hot path uses the OS page cache, not Java heap. 4–8 GB heap is typically sufficient for a broker handling hundreds of GB of throughput. The rest of the RAM (the majority) should be available for the page cache. A 32 GB server should have ~6 GB heap and ~24 GB available for page cache.

**G1GC tuning:**
- `MaxGCPauseMillis=20` tells G1 to target 20ms pauses. Aggressive for Kafka; adjust based on actual GC logs.
- `InitiatingHeapOccupancyPercent=35` starts concurrent GC earlier, before the heap fills up and triggers a full GC.
- `G1HeapRegionSize=16m` larger regions reduce the number of regions G1 tracks, lowering overhead at high heap sizes.

**ZGC (Kafka 3.3+)**: ZGC gives sub-millisecond GC pauses but requires more CPU. Use it on latency-sensitive brokers with ample CPU headroom.

---

## Producer Throughput Tuning

```java
// High-throughput producer
props.put("batch.size", 65536);           // 64 KB batches (default 16 KB)
props.put("linger.ms", 10);              // wait 10ms to fill batches
props.put("compression.type", "lz4");   // compress batches
props.put("buffer.memory", 67108864);   // 64 MB buffer (default 32 MB)
props.put("max.request.size", 1048576); // 1 MB max request
props.put("send.buffer.bytes", 131072); // 128 KB TCP send buffer
```

The key interaction: `batch.size` is the maximum batch size. `linger.ms` is how long to wait for the batch to fill. Setting `linger.ms=0` with `batch.size=64KB` means batches are almost always sent small (default 16 KB or less), because the sender doesn't wait for more records.

**Throughput vs latency tradeoff**: `linger.ms=5` with `batch.size=64KB` will coalesce more records per batch, increasing throughput but adding up to 5ms of additional latency. For event pipelines (not user-facing), `linger.ms=5` to `linger.ms=50` is common.

---

## Consumer Throughput Tuning

```java
// High-throughput consumer
props.put("fetch.min.bytes", 65536);         // 64 KB min fetch (wait for data to accumulate)
props.put("fetch.max.wait.ms", 500);         // wait up to 500ms for min bytes
props.put("max.partition.fetch.bytes", 1048576); // 1 MB per partition per fetch
props.put("max.poll.records", 500);          // process 500 records per poll
props.put("receive.buffer.bytes", 131072);  // 128 KB TCP recv buffer
```

`fetch.min.bytes` and `fetch.max.wait.ms` are the consumer equivalent of `linger.ms` on the producer. Setting `fetch.min.bytes=64KB` tells the broker "don't respond to my FetchRequest until you have at least 64 KB to send." This reduces the number of small responses when the topic is sparse.

---

## Partition Count and Throughput

More partitions = more parallelism = higher throughput, up to a point. Each partition is a file descriptor and a thread on the broker. Too many partitions cause:

- **Controller overhead**: the controller manages partition leadership. 10,000+ partitions per cluster is manageable; 1,000,000+ requires careful planning.
- **End-to-end latency increase**: with `acks=all` and many partitions, leader election storms on broker restart take longer.
- **Rebalance time**: more partitions = longer consumer group rebalances.

**Rule of thumb**: 1 partition per consumer throughput of ~10–50 MB/s. A topic with 10 GB/s throughput needs ~200–1000 partitions (depends on message size and consumer logic).

---

## Monitoring with JMX Metrics

Key JMX metrics to watch:

```
kafka.server:type=BrokerTopicMetrics,name=MessagesInPerSec
kafka.server:type=BrokerTopicMetrics,name=BytesInPerSec
kafka.server:type=BrokerTopicMetrics,name=BytesOutPerSec
kafka.network:type=RequestMetrics,name=RequestsPerSec,request=Produce
kafka.network:type=RequestMetrics,name=TotalTimeMs,request=Produce
kafka.server:type=ReplicaManager,name=UnderReplicatedPartitions  # ALERT: should be 0
kafka.controller:type=KafkaController,name=ActiveControllerCount  # ALERT: should be 1
kafka.server:type=KafkaRequestHandlerPool,name=RequestHandlerAvgIdlePercent  # ALERT: < 30%
```

`RequestHandlerAvgIdlePercent` below 30% means the broker's request handler threads are saturated. Add brokers or reduce partition count per broker.

---

## Key Takeaways

- Keep JVM heap small (4–8 GB). Let OS page cache use the rest.
- `vm.swappiness=1` prevents catastrophic page cache eviction.
- Use G1GC with `MaxGCPauseMillis=20` and `InitiatingHeapOccupancyPercent=35`.
- Producer throughput: increase `batch.size`, set `linger.ms=5-50`, use lz4 compression.
- Consumer throughput: increase `fetch.min.bytes`, set `fetch.max.wait.ms=500`.
- Monitor `UnderReplicatedPartitions` (should be 0) and `RequestHandlerAvgIdlePercent` (should be > 30%) as primary broker health signals.

---

## Debugging Kafka Performance

| Symptom | Likely cause | Fix |
|---------|-------------|-----|
| Producer throughput far below disk speed | `linger.ms=0` with small batches; compression disabled | Set `linger.ms=5–50`, increase `batch.size` to 64–256 KB, enable `compression.type=lz4` |
| Consumer lag growing under normal load | Consumer processing slower than produce rate; too few partitions | Profile per-record processing time; increase partition count; add consumers up to partition count |
| `RequestHandlerAvgIdlePercent` below 30% | Broker request handler threads saturated | Add more brokers and rebalance partitions; reduce `num.partitions` per broker; increase `num.network.threads` and `num.io.threads` |
| GC pause causing replication lag (ISR shrinks) | G1GC `MaxGCPauseMillis` too aggressive or heap too large | Tune `InitiatingHeapOccupancyPercent=35`; reduce heap to 4–6 GB; switch to ZGC on Kafka 3.3+ for latency-sensitive brokers |
| Consumer read latency spike under heavy write load | Page cache thrashing: broker writing large batches evicting consumer hot segments | Tune `vm.dirty_ratio=80` and `vm.dirty_background_ratio=5`; ensure broker RAM is > 2× hot segment size; use separate disks for hot topics |
| Disk I/O saturation at peak | Too many partitions per disk; small random writes (not sequential) | Use XFS with `noatime`; use JBOD across multiple disks; limit partitions per broker to match disk throughput |
| `UnderReplicatedPartitions` spike during traffic increase | Followers can't keep up with leader throughput | Check `replica.fetch.max.bytes` (default 1 MB); tune `replica.fetch.min.bytes` and `replica.fetch.wait.max.ms`; add broker capacity |

### Diagnose each

```bash
# Request handler thread saturation — alert threshold: < 30%
kafka-jmx.sh --jmx-url service:jmx:rmi:///jndi/rmi://:9999/jmxrmi \
  --object-name 'kafka.server:type=KafkaRequestHandlerPool,name=RequestHandlerAvgIdlePercent' \
  --attributes Value

# Under-replicated partitions — alert threshold: > 0 for more than 60 seconds
kafka-jmx.sh --object-name \
  'kafka.server:type=ReplicaManager,name=UnderReplicatedPartitions' \
  --attributes Value

# GC log inspection (G1GC output)
grep -E "GC\(|pause" /var/log/kafka/gc.log | tail -20

# Disk I/O per partition log directory
iostat -x 1 5    # on the broker host
```

---

## Checkpoint

You're ready for the next module when you can, without looking anything up:

1. Explain why Kafka's read path is fast for hot data: name the kernel mechanism involved and explain why a large JVM heap hurts throughput.
2. State what `vm.swappiness=1` prevents; describe what happens to consumer read latency when page cache is swapped to disk.
3. Explain the interaction between `batch.size` and `linger.ms`: what happens if `linger.ms=0` with `batch.size=64KB` and messages arrive at low volume?
4. Name the consumer-side analogs of `batch.size` (producer) and `linger.ms` (producer) and state what each controls.
5. State the two most important G1GC settings for Kafka and explain what `InitiatingHeapOccupancyPercent=35` does.
6. Name the two JMX metrics that are your primary broker health signals, state their alertable thresholds, and explain what each measures.
7. Explain the partition-count throughput trade-off: why more partitions increase parallelism but also increase end-to-end latency and rebalance duration.

➡ Module 10 — Strimzi Kafka on Kubernetes: CRs, KafkaNodePool, and GitOps-friendly operations.
