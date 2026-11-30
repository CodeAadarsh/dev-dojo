# Solution — Design a Time-Series Metrics Store

The flag is `KUBE{gorilla_xor_compresses_time_series}`.

---

## Capacity (derived)

```
Active series          = 10 000 000
Scrape interval        = 15 seconds
Samples/sec            = 10 000 000 / 15 = 666 667 samples/sec

Raw sample size        = 8 bytes timestamp + 8 bytes float64 = 16 bytes
Raw storage/sec        = 666 667 × 16 = 10 667 KB/sec = 10.4 MB/sec
Raw storage/day        = 10.4 × 86 400 = 898 GB/day uncompressed

Gorilla compression    = ~12:1
Compressed/day         = 898 / 12 = 74.8 GB/day
90-day retention       = 74.8 × 90 = 6.7 TB compressed (hot tier)

Label index size:
  10 000 000 series × 10 avg labels × 50 bytes/label entry = 5 GB RAM
  (within 8 GB budget)

Query fan-out:
  Typical label selector matches 100–10 000 series
  At 10 000 series × 10 chunks (1.5h each over 15h query range) = 100 000 chunk fetches
  At 1 MB/chunk compressed: 100 GB to fetch and decompress → too much for 2s P99
  → Downsampled blocks (5-min resolution after 7 days) reduce chunk count by 20×
```

---

## Data Model

### Series identity

A time series is uniquely identified by its **label set** (including `__name__` for the metric name):
```
{__name__="http_requests_total", method="GET", status="200", job="api", instance="10.0.1.1:8080"}
```

Each unique label set gets a **series ID** (uint64 fingerprint, often the hash of sorted label pairs). The series ID is the join key between:
1. The **inverted label index** (index → series IDs)
2. The **chunk store** (series ID → list of compressed chunks)

### Inverted label index

```
"method=GET"           → {1, 5, 9, 14, ...}
"status=200"           → {1, 2, 3, 5, ...}
"job=api"              → {1, 2, 5, 7, ...}
"instance=10.0.1.1:8080" → {1, 2, 3, ...}

Query {method="GET", status="200"}:
  intersect({1,5,9,14,...}, {1,2,3,5,...}) = {1,5,...}
```

Prometheus stores this index in memory (using an in-memory postings list). Mimir/Cortex store it in Cassandra or on object store for durability.

### Chunk layout

```
Block (2h of data for all series):
├── meta.json        (block ID, time range, series count)
├── chunks/
│   └── 000001.chunks  (compressed chunk data for all series in this block)
├── index            (inverted label index for this block's time range)
└── tombstones       (deleted series markers)
```

A chunk stores up to 120 samples (15s × 120 = 30 minutes). Multiple chunks per series per block.

### Cardinality limits

Prometheus config: `storage.tsdb.max-active-series = 5 000 000` (per instance).
Mimir config: `max_global_series_per_user = 10 000 000` (per tenant).

Exceeding the limit: new series are rejected with HTTP 429. This prevents OOM from cardinality explosions.

---

## Compression

### Gorilla algorithm (Facebook, 2015)

**Timestamp compression (delta-of-delta):**

```
Raw timestamps (unix milliseconds, 15s scrape interval):
  t0 = 1 700 000 000 000  (64 bits)
  t1 = 1 700 000 015 000
  t2 = 1 700 000 030 000
  t3 = 1 700 000 044 999  (1ms late — scrape jitter)

Deltas:
  d1 = t1 - t0 = 15 000 ms
  d2 = t2 - t1 = 15 000 ms
  d3 = t3 - t2 = 14 999 ms

Delta-of-deltas (DoD):
  DoD2 = d2 - d1 = 0
  DoD3 = d3 - d2 = -1

Encoding:
  DoD = 0:        1 bit  ("0")
  DoD ∈ [-63,64]: 3 bits control + 7 bits = 10 bits
  DoD ∈ [-255,256]: 3 bits + 9 bits
  else:           full 64-bit (rare)

For perfectly regular scrapes: DoD = 0 → 1 bit per timestamp.
Typical result: ~14 bits/timestamp vs 64 bits raw = 4.6:1 on timestamps alone.
```

**Value compression (XOR):**

```
Values (slowly-changing CPU metric, ~65% utilization):
  v0 = 0.645  (float64 bit pattern: 0x3FE4A3D70A3D70A4)
  v1 = 0.647  (float64 bit pattern: 0x3FE4B851EB851EB8)

XOR:
  v0 XOR v1 = 0x0000133BFBFBE05C

Leading zeros: 16 bits  (the high bits are identical — same exponent, similar mantissa)
Trailing zeros: 2 bits

Encode: control bits (5 bits) + significant bits = ~40 bits vs 64 bits raw
```

**Combined result:** ~1.37 bytes/sample (Gorilla paper, production Prometheus telemetry). This is a 11.7:1 compression vs raw 16 bytes/sample.

### Why it works so well

Metrics that change slowly (CPU %, request rates, memory usage) have XOR patterns with many leading zeros. Metrics that are counters (monotonically increasing) also benefit because the increment per interval is small and consistent. Only fast-changing random values (e.g., noise metrics, hash values) don't compress well under Gorilla.

---

## Ingest Path

```
Prometheus Agent (scrape loop, every 15s):
  1. Scrape target → { metric_name, labels, timestamp, value }
  2. Encode as Snappy-compressed protobuf
  3. POST /api/v1/write to Mimir Distributor

Mimir Distributor (stateless):
  1. Validate samples
  2. Hash each series fingerprint to consistent-hash ring
  3. Forward to 3 ingesters (replication factor 3) in parallel
  4. Wait for ACK from 2 of 3 (quorum write)

Mimir Ingester (stateful):
  1. Write to WAL first (every sample appended to WAL on local SSD)
  2. Update in-memory head chunks (Gorilla-compressed, per series)
  3. Accumulate for 2h (the block duration)
  4. Flush: compress head chunks → upload block to S3
  5. After successful S3 upload: truncate WAL

WAL replay (on crash/restart):
  1. Read WAL from last checkpoint
  2. Reconstruct in-memory head chunks
  3. Resume accepting scrapes
  → maximum data loss: 0 samples (WAL is written before ACK)
```

**Head chunk:** The in-memory buffer for the current 2h window. All recent data lives here. Queries for recent data hit the head chunk directly (no S3 fetch needed), giving < 10 ms latency for recent data.

**Compaction:** Background Compactor service:
1. Merges 2h blocks into 24h blocks (better S3 read amplification for queries).
2. Runs downsampling: for data > 7 days, writes 1-min resolution blocks; for > 30 days, 5-min resolution.
3. Deletes expired blocks (beyond retention window).

---

## Query Engine

```
Client: query_range?query=rate(http_requests_total{job="api"}[5m])&start=T1&end=T2&step=60s

Query Frontend:
  1. Parse PromQL
  2. Split time range: T1–T2 → N sub-ranges (e.g., 1h each)
  3. Queue sub-queries; cache completed sub-ranges (Redis)

Querier (per sub-range):
  1. Label selector {job="api"} → series IDs
     (look up in memory from ingesters for recent data; in S3 index for historical)
  2. Time range → which blocks cover this range
     (head chunks from ingesters + blocks from S3)
  3. For each matching series: fetch and decompress relevant chunks
  4. Evaluate PromQL: rate() = (last - first) / duration for each 5m window
  5. Return result as vector

Merge at Query Frontend:
  Merge results from all querier sub-ranges → sort by timestamp → return JSON

Downsampling for long ranges:
  Query covers > 7 days:
    Use 1-min resolution blocks (20× fewer samples, 20× faster)
  Query covers > 30 days:
    Use 5-min resolution blocks (100× fewer samples, 100× faster)
  Tradeoff: instant queries always use full resolution; range queries use downsampled
```

---

## Failure modes

| Scenario | Effect | Fix |
|----------|--------|-----|
| Ingester crash | In-memory head chunks lost | WAL replay on restart; RF=3 means 2 ingesters have the data |
| S3 upload failure | Block stuck in ingester memory | Retry with exponential backoff; WAL not truncated until upload succeeds |
| High cardinality label | Label index OOM | `max_global_series_per_user` limit; alert at 80% threshold |
| Query fan-out too large | Querier OOM | `max_fetched_chunks_per_query` limit; fail fast with 422 |

---

## What a staff engineer pushes back on

1. **"Can't we store metrics in a relational DB like TimescaleDB?"** — TimescaleDB is excellent for mid-scale (< 100K series) but its per-row overhead (~50 bytes in PostgreSQL) vs Gorilla's 1.37 bytes/sample means 36× higher storage costs at 10M series. The lack of Gorilla compression in row-store DBs is the fundamental constraint.

2. **"Why not keep all data in-memory (like original Prometheus)?"** — 10M series × 90 days × 666 K samples/sec × 1.37 bytes/sample = 7.3 TB. No server has 7.3 TB RAM. The tiered architecture (head in RAM, historical on S3) exists precisely because only the recent 2h needs sub-10ms access.

3. **"Downsampling loses data — isn't that dangerous?"** — The original raw data is preserved. Downsampling creates *additional* lower-resolution copies for query performance. You can always fall back to full resolution. The tradeoff: a 7-day range query at 15s resolution = 40 320 data points per series. At 5-min resolution = 2 016. The chart looks the same; the query is 20× faster.
