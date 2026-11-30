# Design a Time-Series Metrics Store (Prometheus/Mimir-style)

A Grafana Cloud engineering post-mortem lands in your inbox: *"We accepted a new enterprise customer with 50 000 unique metric series emitting 10 million unique label value combinations per week. Within 48 hours, the TSDB's series index used 80 GB of RAM — 10× our budget. Queries went from 50 ms to 25 seconds. The root cause: the customer's Kubernetes setup emits a unique `pod_uid` label for every short-lived pod. This creates unbounded label cardinality."*

You are designing the TSDB layer. The core design questions: how is time-series data structured, compressed, and stored? What makes it fast to query? And how do you prevent cardinality explosions from taking down the entire system?

## Context

`setup.sh` creates a work directory:

```
~/.kube-dojo-work/12-design-a-metrics-tsdb/
└── design.md    # fill every required section
```

## Scale targets

Design for a medium-scale deployment:

| Metric | Value |
|--------|-------|
| Active time series | 10 000 000 |
| Scrape interval | 15 seconds |
| Samples/sec ingest | 10 000 000 / 15 = 666 667 samples/sec |
| Sample size (compressed) | ~1.37 bytes/sample (Gorilla paper result) |
| Retention | 90 days (hot) + 1 year (downsampled) |
| Query P99 latency | ≤ 2 s for instant queries; ≤ 10 s for range queries over 7 days |

## Functional Requirements

1. **Ingest** — accept metric samples: `{metric_name, label_set, timestamp, value}`.
2. **Label indexing** — look up all series matching a label selector: `{job="api", env="prod"}`.
3. **Storage** — persist samples efficiently with high compression.
4. **Query** — PromQL queries: instant vector, range vector, aggregations.
5. **Downsampling** — reduce resolution of old data: 1-min averages after 7 days, 5-min averages after 30 days.
6. **Retention** — delete data older than the configured retention window.
7. **Cardinality limits** — reject ingestion that would exceed per-tenant series limits.

## Non-Functional Requirements

| Property | Target |
|----------|--------|
| Ingest throughput | 666 667 samples/sec |
| Compression ratio | ≥ 10:1 vs raw (timestamp + float64) |
| Query latency | ≤ 2s instant, ≤ 10s 7-day range |
| Label index memory | ≤ 8 GB for 10M active series |
| Availability | 99.9% |

## Capacity Estimation

Starting numbers:

| Parameter | Value |
|-----------|-------|
| Active series | 10 000 000 |
| Scrape interval | 15 seconds |
| Sample = timestamp (int64) + value (float64) | 16 bytes raw |
| Gorilla compression ratio | ~12:1 (1.37 bytes/sample) |
| Retention: hot | 90 days |

Derive: raw samples/sec, raw storage/day, compressed storage/day, 90-day compressed storage, label index size (labels per series × bytes per label), query fan-out at 10M series.

## Mission

Write `design.md` with all five required sections.

### Required sections

| Section heading | What a strong answer covers |
|-----------------|-----------------------------|
| `## Requirements` | Functional + non-functional + capacity derived |
| `## Data Model` | The time-series data model (metric name + labels = series identity); chunk layout; inverted label index |
| `## Compression` | Gorilla's delta-of-delta for timestamps + XOR for values; why this achieves 12:1 on typical metrics; the chunk format |
| `## Ingest Path` | Write path from scrape to durable storage; WAL; head chunk in memory; flush to blocks; compaction |
| `## Query Engine` | Label selector → series lookup → chunk fetch → PromQL execution; pushdown; downsampling |

### Key design decisions the verifier checks

Your `## Compression` section must mention **gorilla** or **xor** AND **delta** (or delta-of-delta).

Your `## Data Model` section must mention **cardinality** (the cardinality problem) OR **label** (inverted label index).

Your `## Ingest Path` must mention **WAL** or **head chunk** (the memory buffer before flush).

## The data model — metric identity and the inverted index

A time series is uniquely identified by its **metric name + complete label set**:

```
# Two different series:
http_requests_total{method="GET",  status="200", service="api"} = 1234
http_requests_total{method="POST", status="200", service="api"} = 567

# Same series, different timestamps:
http_requests_total{method="GET", status="200", service="api"} @T=1000 = 1230
http_requests_total{method="GET", status="200", service="api"} @T=1015 = 1234
```

Each series has an internal ID (a 64-bit int, the series fingerprint or hash of the label set). The **inverted label index** maps each label key-value pair to a set of series IDs that carry that label:

```
"method=GET"  → {series_1, series_5, series_9, ...}
"env=prod"    → {series_1, series_2, series_3, ...}

Query {method="GET", env="prod"}:
  series = intersect("method=GET", "env=prod") = {series_1}
```

The index lives in memory (Prometheus) or in a persistent index store (Mimir/Thanos). Its size is proportional to the number of active series × average labels per series.

## The cardinality problem

Every unique label value combination creates a new series. If a Kubernetes pod label (`pod_uid`) generates a new unique value for every pod restart:

```
http_requests_total{pod_uid="abc-123-..."}  → series_N
http_requests_total{pod_uid="def-456-..."}  → series_N+1
http_requests_total{pod_uid="ghi-789-..."}  → series_N+2
...
```

At 1 000 restarts/hour × 50 services × 24 hours = 1 200 000 new series/day. Each series requires index memory. After 7 days: 8.4 million unique series from just this one label. The inverted index for `pod_uid` has 8.4M entries, all pointing to different single-series sets. Any query touching `pod_uid` must scan 8.4M index entries.

The fix: **drop high-cardinality labels at scrape time** using relabeling rules. Never use `pod_uid` (UUID) as a label; use `pod_name` (stable string with ≤ N replicas per service).

## Gorilla compression — why it's so effective

Facebook's Gorilla paper (2015) showed that most time-series values change very slowly relative to their magnitude:

- **Timestamp delta-of-delta:** scrape intervals are regular (15 sec). `delta = ts[i] - ts[i-1] = 15 000 ms`. `delta_of_delta = delta[i] - delta[i-1] ≈ 0` for most samples. This can be encoded in 1–2 bits for regular series, vs 64 bits for raw int64.
- **Value XOR:** `val[i] XOR val[i-1]` produces a small number when consecutive values are similar (e.g., a CPU counter that increments by ~100 each scrape). Leading/trailing zeros of the XOR result can be omitted, reducing to ~4 bytes for slowly-changing values.

Combined result: ~1.37 bytes/sample vs 16 bytes raw = **11.7:1 compression ratio**.

## Architecture sketch

```
  Prometheus Agent / Scrape loop
         |
         | Remote Write (HTTP + Snappy-compressed protobuf)
         v
  ┌─────────────────────────────┐
  │     Distributor              │  hash-partitions series to ingesters
  └──────────────┬──────────────┘
                 │
     ┌───────────┴───────────┐
     v                       v
  ┌────────┐           ┌────────┐
  │Ingester│           │Ingester│  (stateful: holds head chunks in memory)
  └───┬────┘           └───┬────┘
      │   WAL              │
      │  (disk)            │  flush every 2h
      v                    v
  Object Store (S3): blocks (2h chunks, compressed)
  Index (Cassandra / TSDB TSDB-index): label → series IDs

  ┌───────────────────────────┐
  │   Querier (stateless)      │  fan-out to ingesters (in-memory) + blocks (S3)
  └───────────────────────────┘
  ┌───────────────────────────┐
  │   Query Frontend           │  splits time ranges; caches results
  └───────────────────────────┘
  ┌───────────────────────────┐
  │   Compactor                │  merges blocks; runs downsampling
  └───────────────────────────┘
```

## Verify

```bash
bash courses/course-14-system-design/challenges/12-design-a-metrics-tsdb/verify.sh
```

All five sections + Gorilla/XOR/delta mentioned + cardinality/label mentioned + WAL/head chunk mentioned → flag printed.
