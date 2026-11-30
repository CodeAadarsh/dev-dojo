# Solution — Design a Log Store (Loki-style)

The flag is `KUBE{labels_index_logs_not_content}`.

---

## Capacity (derived)

```
Raw ingest/day            = 100 GB uncompressed
Peak (2×)                 = 200 GB/day  =  200 × 10^9 / 86 400 =  2 314 KB/s raw
Compression ratio         = 10:1 (gzip on structured JSON logs)
Compressed storage/day    = 10 GB → peak 20 GB/day
Compressed throughput     = 231 KB/s (average), 463 KB/s (peak)

Chunk size (compressed)   = 1 MB
Chunks written/day        = 10 GB / 1 MB = 10 000 chunks/day
Chunks written/sec        = 10 000 / 86 400 ≈  0.116  chunks/sec
                            (peak 2×)      ≈  0.23   chunks/sec  — trivial for S3

90-day retention storage  = 10 GB/day × 90 = 900 GB compressed
                          = (900 GB × 1.1 overhead) ≈ 1 TB raw object store

Index size estimate:
  10 000 unique streams × 90 days × 288 chunks/day/stream
  = 10 000 × 90 × 288 = 259 200 000 index entries
  At 100 bytes/entry  = ~26 GB index (Cassandra / TSDB on disk)

Write IOPS to S3:
  10 000 chunks/day / 86 400 ≈ 0.12 PUTs/sec  — far below S3 limits
  At 2× peak: 0.23 PUTs/sec
```

---

## Architecture

### Ingest path

```
  Promtail/Alloy Agent  (on every K8s node)
         |
         |  HTTP POST /loki/api/v1/push
         v
  ┌─────────────┐
  │ Distributor │  stateless; validates labels; consistent-hash routes to ingesters
  └──────┬──────┘
         │  gRPC, replication factor = 3
    ┌────┴────┐
    v         v
  ┌──────┐  ┌──────┐
  │Inger-│  │Inger-│  stateful; buffer chunks in memory; flush to object store
  │ ster │  │ ster │  on size (1 MB) or time (5 min), whichever comes first
  └──┬───┘  └──┬───┘
     │          │
     └────┬─────┘
          │  gzip chunk upload
          v
     Object Store (S3)
     Bucket layout: loki/tenant/{org_id}/chunks/{stream_fingerprint}/{chunk_id}

     Index (TSDB files, also shipped to object store)
     Maps: stream_fingerprint → list of {chunk_id, min_ts, max_ts}
```

**Statefulness note:** Ingesters are stateful — they hold un-flushed chunks in memory. A graceful shutdown (SIGTERM) triggers a flush-to-object-store. A crash before flush loses up to 5 minutes of logs (configurable). For production: set `replication_factor=3` so any single ingester crash does not lose data — two replicas still hold the chunk.

### Query path

```
  Grafana / logcli
         |  LogQL query
         v
  ┌──────────────────┐
  │  Query Frontend  │  splits time range into sub-queries; queues in scheduler
  └────────┬─────────┘
           │
      ┌────┴────┐
      v         v
  ┌────────┐ ┌────────┐
  │Querier │ │Querier │  look up index; fetch chunks from S3; execute LogQL
  └────────┘ └────────┘
```

---

## Label Index

### What is a label?

A label is a key-value pair attached to a log stream at ingest time: `{app="payments", env="prod", cluster="k8s-prod-1"}`. Every unique combination of label key-value pairs defines a **stream**. The index maps stream fingerprints to chunk references.

### What is NOT indexed

Log content — the text of each log line — is NOT indexed. Loki does not build an inverted index over log tokens. This is the fundamental design tradeoff vs Elasticsearch.

**Consequence:** a query like `{app="payments"} |= "NullPointerException"` requires:
1. Index lookup for `{app="payments"}` → list of chunk refs (fast, O(label cardinality))
2. Fetch each chunk from S3 (parallel, bounded by chunk count)
3. Scan each chunk line-by-line for the string (CPU-bound, proportional to log volume)

For a service with 10 GB/day of logs queried over 1 hour, that is ~420 MB of chunks to scan. At 500 MB/s CPU throughput, that is under 1 second. Acceptable.

### The cardinality problem

A label with N unique values creates N index entries per time period. For N = 10 (services), the index is small and fast. For N = 10 000 000 (trace_id), the index explodes:

```
Label: trace_id=<hex64>
Unique values/day:  10 000 000  (each request gets a unique trace_id)
Index entries/day:  10 000 000
90-day index:       900 000 000 entries
Single query:       must scan ALL 900M entries to find matching stream fingerprints
                    before even fetching a single chunk
                    → 45s query time, then timeout
```

The cardinality problem manifests as: **slow queries, high ingester memory, index DB OOM**.

### Mitigation strategies

| Approach | How |
|----------|-----|
| Keep label cardinality < 50 per key | Enforce at ingest (drop or relabel high-cardinality labels) |
| Use structured log fields for high-cardinality data | `trace_id` goes in JSON body, not in labels |
| LogQL JSON parser filter | `{app="payments"} \| json \| trace_id="abc"` — label filter first, field filter second |
| Stream selector limits | Loki config: `max_streams_per_user = 10000`; excess streams → HTTP 429 |
| Relabeling rules | Promtail/Alloy: drop `pod` label (use `pod_name` regex with fewer values), drop `instance` |

**What broke in the incident:** a developer added `{pod_id=<pod_uid>}` where `pod_uid` is a UUID unique per pod lifecycle. With 2 000 pods cycling through ~10 restarts/day, `pod_uid` creates 20 000 unique values/day. After 90 days, the index has 1.8M entries for `pod_id` alone. The fix: relabel `pod_id` to `pod_name` (stable across restarts), which has 2 000 unique values, not 1.8M.

---

## Query Path

```
LogQL:  {app="payments", env="prod"} |= "ERROR" | json | level="error" | rate[5m]

Step 1: Query Frontend receives request
        Splits time range: 24h → 24 × 1h sub-queries
        Queues in query scheduler

Step 2: Querier picks up a sub-query
        Consults index: stream_fingerprint({app="payments",env="prod"}) → 288 chunk refs
        Fetches chunks from S3 in parallel (up to 50 concurrent requests)

Step 3: LogQL pipeline execution (per chunk):
        a. Line filter: drop lines not matching |= "ERROR"  (fast, early exit)
        b. JSON parser: parse remaining lines as JSON
        c. Label filter: keep lines where level="error"
        d. Rate aggregation: count matches per 5m bucket

Step 4: Query Frontend merges results from all 24 queriers, sorts by time, returns to Grafana
```

**Tail (live log streaming):**
- Client opens WebSocket to `GET /loki/api/v1/tail?query={app="payments"}`
- Query Frontend opens a tail connection to all ingesters matching the stream
- Ingesters push new log entries in near-real-time (< 1s lag for in-memory chunks)
- S3 is NOT used for tail — only in-memory ingester chunks

---

## Retention

**Configuration (per tenant, in Loki config):**
```yaml
limits_config:
  retention_period: 90d       # delete after 90 days
  retention_stream:
    - selector: '{env="dev"}'
      period: 7d              # dev logs kept only 7 days
```

**Compaction:**
The table manager / compactor periodically merges small chunks (from low-traffic streams that flush frequently at the time threshold, not the size threshold) into larger chunks. This reduces S3 API call overhead for queries that must fetch many small chunks.

**Tiering:**
- Hot tier (last 30 days): Standard S3 storage class; aggressive caching in querier
- Cold tier (30–90 days): S3-IA (infrequent access); no caching; slower queries acceptable

**Delete path:**
```
Compactor marks chunks with created_at < (now - retention_period) as "tombstoned"
→ after tombstone grace period (24h), deletes from S3
→ removes from index
```

---

## Failure modes and bottlenecks

| Scenario | Effect | Fix |
|----------|--------|-----|
| Ingester crash before flush | Up to 5 min of logs lost (1 replica) | replication_factor=3; at-least-one remaining replica has the chunk |
| S3 throttling (too many PUTs) | Chunk upload backs up; ingester memory fills | Use S3 request rate limits; exponential backoff; shard object paths |
| High-cardinality label added | Query times explode; index DB OOM | Enforce `max_streams_per_user`; alert on stream count delta |
| Query frontier too large | Querier OOM fetching too many chunks | Per-query chunk size limit; `query_timeout`; `max_chunks_per_query` |
| Distributor overloaded | Drops pushes (HTTP 429) | Add distributor replicas; Promtail retry with backoff |

---

## What a staff engineer pushes back on

1. **"Can we just use Elasticsearch like everyone else?"** — ES inverts every token of every log line. At 100 GB/day, the inverted index grows to 500+ GB. Query latency is lower for free-text search, but storage and indexing cost is 5–10× higher. Loki's model wins when you have good labels and use structured logging. If you need full-text search with no labels, use OpenSearch.

2. **"Let's add `request_id` as a Loki label to correlate logs."** — request_id has infinite cardinality (one per request, millions per day). Put it in the JSON log body. The LogQL JSON parser handles `{app="payments"} | json | request_id="uuid"` efficiently once you've narrowed to the right stream.

3. **"Why not store raw logs in PostgreSQL?"** — 10 GB/day compressed = 100 GB/day uncompressed. PostgreSQL TOAST compression is not designed for append-only time-series log data. IOPS and table bloat would be catastrophic. Object store is 10–100× cheaper for this workload and naturally immutable (write once, read many).
