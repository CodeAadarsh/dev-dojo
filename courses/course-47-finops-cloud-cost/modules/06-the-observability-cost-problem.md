# The Observability Cost Problem

In January 2024, a platform team at a mid-size SaaS company added `pod_name` as a label to their `http_request_duration_seconds` histogram during a production incident investigation. The label was useful — it let them see per-pod latency variance during the incident. When the incident ended, the label stayed. By February, Grafana Cloud sent an automated alert: "Active series count has exceeded 5 million on your account." The monthly metrics bill had jumped from roughly $1.20 to $750. Dashboard load times went from 2 seconds to 45 seconds. The cardinality of a single label on a single metric had multiplied the entire metric's series count by 500.

This module covers why observability costs — metrics, logs, traces — scale exponentially rather than linearly, how to model the cost of the LGTM stack (Loki, Grafana, Tempo, Mimir), and the specific levers that keep a 100 GB/day log pipeline from becoming a runaway bill. If you run the LGTM stack at SAP AI Core, the math in Section 4 is your day job.

---

## 1. The Three Axes of Observability Cost

Observability cost grows along three independent dimensions:

```
┌─────────────────────────────────────────────────────────────────────────┐
│                   OBSERVABILITY COST CUBE                               │
│                                                                         │
│         CARDINALITY                                                     │
│         (series count)                                                  │
│              │                                                          │
│              │                                                          │
│              │                                                          │
│              └──────────────────── VOLUME ──────────────────────▶       │
│             /                      (GB/day ingest)                      │
│            /                                                            │
│           ▼                                                             │
│       RETENTION                                                         │
│       (days stored)                                                     │
│                                                                         │
│  Total cost ≈ f(cardinality × retention) for metrics                   │
│             + f(volume × retention) for logs                            │
│             + f(span_rate × retention) for traces                       │
└─────────────────────────────────────────────────────────────────────────┘
```

**Cardinality** is the dominant cost axis for metrics. Each unique combination of label values creates a new time series. Series are stored in memory (in Prometheus/Mimir ingesters) and on disk. Memory is the hard limit — when series count exceeds ingester RAM, queries fail and ingesters OOM.

**Volume** is the dominant cost axis for logs. Every byte ingested is processed, compressed, indexed, and stored. For traces, volume corresponds to span rate (spans per second). Unlike metrics, logs and traces do not have a "cardinality" problem — they scale linearly with volume. But volume can be large.

**Retention** multiplies both. A metric stored for 1 year costs 12× more storage than the same metric stored for 1 month. A log pipeline retaining 90 days costs 3× more than 30 days. Retention decisions are set once and forgotten — making them one of the most cost-impactful decisions that rarely gets revisited.

---

## 2. Cardinality Math: The Series Explosion

The Prometheus data model: each metric is a family of time series. Each series is uniquely identified by the metric name plus a label set. Series count is the product — not the sum — of label cardinalities.

```
series_count(metric) = Π cardinality(label_i)
                     = cardinality(label_1) × cardinality(label_2) × ...
```

This is the formula from Challenge 06. A metric with labels `{status_code, method, service}` has:
```
series_count = cardinality(status_code) × cardinality(method) × cardinality(service)
             = 20 × 5 × 10
             = 1,000 series
```

Add `pod_name` with 500 unique pod instances:
```
series_count = 20 × 5 × 10 × 500
             = 5,000,000 series  (5,000× increase)
```

**Cost impact (illustrative Grafana Cloud pricing, $0.15 per 1,000 active series/month):**
```
Before (1,000 series): 1 × $0.15 = $0.15/month per metric
After  (5M series):  5,000 × $0.15 = $750/month per metric

If 10 metrics add pod_name:
  Total bill: 10 × $750 = $7,500/month
```

**Common high-cardinality labels to avoid:**

| Label | Why dangerous | Alternative |
|-------|--------------|-------------|
| `pod_name` or `pod` | 100-10,000 unique values, changes with every rollout | Use `deployment` or `service` |
| `request_id` | Unique per request — unlimited cardinality | Never use in metrics; trace context only |
| `user_id` | 1M+ unique values | Bucket into cohorts; track count not identity |
| `path` with IDs | `/users/12345/orders` = 1 series per user | Normalize: `/users/{id}/orders` |
| `container_id` | Changes with every restart | Use `container_name` |
| `instance` on k8s | 100-1000 pod IPs, changes on restarts | Aggregate at service level |

**The cardinality budget framework:**

Before instrumenting, budget the series count:
```
Metric: http_request_duration_seconds (histogram, 15 le buckets)
Labels to add: service (50), status (5), method (4)
  Baseline series: 50 × 5 × 4 × 15 = 15,000

Proposed addition: env (2 values: prod/staging)
  New series: 15,000 × 2 = 30,000 (doubles the metric)
  Acceptable if retention is short or query performance allows

Proposed addition: pod_name (300 pods)
  New series: 15,000 × 300 = 4,500,000
  Monthly cost increase: 4,500 × $0.15 = $675/month
  REJECT: use aggregation rules to record per-service metrics separately
```

---

## 3. The LGTM Stack Cost Model

The LGTM stack (Loki for logs, Grafana for visualization, Tempo for traces, Mimir for long-term metrics) is the dominant self-hosted observability stack for Kubernetes-native teams. Each component has a distinct cost model.

**Mimir (long-term metrics storage):**

Mimir is the horizontally scalable metrics backend that extends Prometheus. Its cost components:
- **Ingester RAM** (dominant): each active series consumes ~350-500 bytes of RAM in the ingester. 1M series = 350-500 MB per ingester, with 3 ingesters for HA = 1-1.5 GB dedicated to series metadata alone.
- **Object storage (S3/GCS)**: compacted blocks at ~1-2 bytes/sample. At 15s scrape interval: 2 samples/min × 60 min × 24hr = 2,880 samples/series/day. For 1M series: 1M × 2,880 × 2 bytes/day ≈ 5.5 GB/day compressed.
- **Ruler + querier compute**: scales with query volume, not series count.

```
Mimir cost model for 1M active series (self-hosted):
  Ingesters (3× HA): 3 × r6i.large (16 GB) = 3 × $0.126/hr = $272/month
  S3 storage (90-day): 5.5 GB/day × 90 days × $0.023/GB = $11.40/month
  Compactor/ruler/querier: 2-4 m5.large pods ≈ $138/month
  Total: ~$421/month for 1M active series

Grafana Cloud equivalent: 1M series × $0.15/1000/month = $150/month
  → Self-hosted may cost more at this scale once ops time is counted
  → Self-hosted wins at 5M+ series where managed costs grow super-linearly
```

**Loki (log storage):**

Loki's cost model: ingest throughput drives compute (ingester pods), and stored log volume drives object storage.

```
Loki cost components:
  Ingester pods: scale with log ingest rate (MB/s)
    Rule of thumb: 1 ingester pod per 10 MB/s sustained throughput
    
  Object storage (S3): stores compressed log chunks
    Loki compression ratio: typically 5-10× on structured logs
    Rule of thumb: 100 GB/day raw → 15-20 GB/day compressed → $0.023/GB
    
  Index: BoltDB-Shipper (or TSDB-based index) for label lookup
    Typically 5-10% of raw log size
    
  Querier pods: scale with active query load
    For 24×7 query load: 2-4 querier pods minimum
```

**Tempo (trace storage):**

Tempo stores traces in object storage only (no inverted index by default). Cost = compressed trace storage × retention.
```
Tempo cost model:
  Span rate: typical microservice = 1-100 spans/request
  At 1M requests/day, 10 spans/req = 10M spans/day
  Average span size: ~500 bytes compressed
  Daily storage: 10M × 500 bytes = 5 GB/day
  Monthly at $0.023/GB: 5 × 30 × $0.023 = $3.45/month storage

  Tempo is typically the cheapest LGTM component unless sampling is off
```

---

## 4. The 100 GB/Day Loki Pipeline: Real Numbers

This section is the applied version of Challenge 07. At SAP AI Core, the LGTM log pipeline processes 100 GB/day of raw log volume from the AI Core Kubernetes clusters — application logs, ingestion pipeline logs, and infrastructure component logs.

**Cost per GB ingested (Grafana Cloud):**

Challenge 07 uses $0.50/GB ingest (Grafana Cloud, illustrative). The full monthly calculation:
```
Ingest cost:
  100 GB/day × 30 days = 3,000 GB/month × $0.50/GB = $1,500/month

Storage cost (30-day retention, S3-equivalent included in Grafana Cloud):
  Included in the ingest price at Grafana Cloud scale

Storage at 90-day retention (additional tiers):
  60 days of additional storage × 100 GB/day = 6,000 GB × ~$0.015/GB = $90/month extra

Total at 30-day retention: $1,500/month
Total at 90-day retention: ~$1,590/month
```

**Self-hosted Loki cost breakdown:**

If running Loki on Kubernetes with S3 backend (the SAP on-prem/cloud-agnostic model):

```
Ingest rate: 100 GB/day = 100 × 1,024 / 86,400 ≈ 1.19 MB/s sustained

Ingester pods (rule: 1 per 10 MB/s → need 1 at this rate, deploy 3 for HA):
  3 × m5.xlarge at $0.200/hr: 3 × $0.200 × 720 = $432/month
  (m5.xlarge for Loki: 16 GB RAM handles active chunk memory well)

S3 storage (Loki compresses ~8:1 on structured K8s logs):
  Raw: 3,000 GB/month
  Compressed stored: 3,000 / 8 = 375 GB/month
  At $0.023/GB: 375 × $0.023 = $8.63/month per month of retention
  For 30-day retention (always 1 month of data stored): $8.63/month
  For 90-day retention: 3 months × $8.63 = $25.89/month

Querier pods (2 for read load):
  2 × m5.large at $0.096/hr: 2 × $0.096 × 720 = $138.24/month

Compactor/index gateway (1 pod):
  1 × m5.large: $69.12/month

Total self-hosted (30-day retention):
  $432 + $8.63 + $138.24 + $69.12 = $647.99/month ≈ $648/month

vs Grafana Cloud: $1,500/month
Self-hosted saves: $852/month = $10,224/year (but adds ops burden)
```

**Cost per GB on self-hosted:**
```
$648/month ÷ 3,000 GB/month = $0.216/GB  (fully-loaded self-hosted)
vs $0.50/GB Grafana Cloud
```

**The cardinality problem in Loki:**

Loki does not have a Prometheus-style series explosion (labels are on log streams, not metrics). But high-cardinality label sets in Loki cause ingester memory problems. Each unique label set is a "stream" — an in-memory buffer in the ingester.

```
Loki stream count = Π cardinality(stream_label_i)

If labels: app (50), namespace (20), level (5), env (2)
  Stream count = 50 × 20 × 5 × 2 = 10,000 streams

If pod_name added (500 pods):
  Stream count = 10,000 × 500 = 5,000,000 streams

Memory per stream (Loki ingester): ~300 bytes overhead + chunk buffer
  At 5M streams: 5M × 300 bytes = 1.5 GB just for stream tracking
  vs 10,000 × 300 = 3 MB without pod_name

The ingester that handled 100 GB/day at 3 ingesters × 16 GB RAM
now needs significantly more RAM or more pods.
Consequence: either more cost (larger nodes, more pods) or chunk flushes every few minutes
(causing excessive S3 write amplification — 10-100× more S3 API calls → S3 cost increases)
```

**What a cardinality blow-up does to the SAP pipeline bill:**

Adding `pod_name` to Loki stream labels for a 500-pod cluster:
```
Before: 10,000 streams × 300 bytes = 3 MB stream metadata
After:  5,000,000 streams × 300 bytes = 1.5 GB stream metadata

Ingester pod memory requirement: 16 GB → 48+ GB per ingester
Current pods: 3 × m5.xlarge (16 GB) = $432/month
Required pods: 3 × r6i.4xlarge (128 GB) = 3 × $1.008/hr × 720 = $2,177/month

Additional cost of pod_name label:
  $2,177 - $432 = $1,745/month extra for one label
Plus S3 write amplification: S3 PUT requests increase 50-100×
  At $0.005/1,000 PUT requests: 100× increase on 1M puts/day = $3,650/month
Total cost of pod_name in Loki: ~$5,400/month extra
```

---

## 5. Log Volume Reduction Techniques

Challenge 07 targets a 60% volume reduction with zero ERROR/FATAL loss. The techniques, in order of impact:

**1. Level filtering (the highest-impact single change)**

DEBUG logs typically constitute 50-70% of raw log volume in development-style configurations deployed to production. At $0.50/GB, eliminating debug:
```
Before: 100 GB/day, 65% DEBUG = 65 GB/day debug
After filter: 35 GB/day
Savings: 65 GB/day × 30 days × $0.50 = $975/month
```

For the SAP pipeline context: if 60% of the 100 GB/day are DEBUG logs, the filter alone saves $900/month on Grafana Cloud.

**2. Deduplication and aggregation**

Many high-volume log patterns are repeated identical lines (health check logs, heartbeats, periodic jobs). Log aggregation collapses repeated lines into a count:
```
Instead of:
  2024-01-01T00:00:01 INFO health-check: OK
  2024-01-01T00:00:11 INFO health-check: OK
  ... (8,640 times/day for a 10-second health check)

Aggregate to:
  2024-01-01T00:00:01 INFO health-check: OK (8,640 occurrences, 24hr)
```

Health checks at 10-second intervals generate 8,640 log lines/day per pod. For 500 pods: 4,320,000 health check log lines/day. At 100 bytes/line: 432 MB/day from health checks alone.

**3. Sampling for high-volume INFO logs**

For INFO-level logs that are useful for debugging but not critical, 10% sampling preserves debuggability at 10% of the cost:
```python
# Sampling filter (keeps all ERROR+, samples INFO at 10%)
import random

def should_keep(line: str) -> bool:
    if any(level in line for level in ['ERROR', 'FATAL', 'WARN', 'CRITICAL']):
        return True
    if 'INFO' in line:
        return random.random() < 0.10  # keep 10% of INFO
    return False  # drop DEBUG
```

**4. Structured logging normalization**

Unstructured logs embed variable data (request IDs, timestamps, payload values) in the log message string — this increases per-line entropy and reduces compression ratio. Structuring moves variable data to fields, keeping the message template constant:

```
Unstructured: "Request 7a2b3c for user 12345 took 142ms with status 200"
Structured:   {"level":"INFO","msg":"Request processed","req_id":"7a2b3c","user_id":12345,"latency_ms":142,"status":200}
```

The structured version compresses 60-80% better in block storage because repeated field names ("level", "msg", "status") compress well, and the message template is constant.

---

## 6. Tiered Retention and Downsampling

**Tiered retention:**

```
Hot tier (0-7 days): stored in Loki ingesters + recent S3 objects, fast query
Warm tier (7-30 days): S3 Standard, normal query speed  
Cold tier (30-90 days): S3 Intelligent-Tiering or S3-IA, 2-4× cheaper storage
Archive (90+ days): S3 Glacier, retrieval takes minutes-hours, 95% cheaper

Cost comparison for 100 GB/day, 90-day retention:
  All Standard:
    90 × 100 × (1/8) GB compressed × $0.023/GB = $25.88/month

  With tiers (days 31-90 on S3-IA):
    Days 0-30: 30 × 12.5 GB × $0.023 = $8.63/month
    Days 31-90: 60 × 12.5 GB × $0.0125 = $9.38/month
    Total: $18.00/month vs $25.88/month
    Savings: 30.5%
```

**Downsampling for metrics:**

Mimir and Prometheus support recording rules that pre-aggregate high-resolution metrics into lower-resolution summaries:

```yaml
# Recording rule: aggregate pod-level metrics to service-level
- record: service:http_request_duration_seconds:p99:5m
  expr: |
    histogram_quantile(0.99,
      sum by (service, status_code) (
        rate(http_request_duration_seconds_bucket[5m])
      )
    )
```

This creates one new series per (service, status_code) combination — perhaps 50 × 5 = 250 series — from the original 5M pod-level series. The original high-resolution series can be retained for 7 days (debugging window) and the aggregated series retained for 1 year (trend analysis).

```
Downsampling cost model:
  High-res (pod-level, 5M series): retain 7 days
    7 days × 5M × 2,880 samples/day × 2 bytes = 201.6 GB
    At $0.023/GB: $4.64/month

  Aggregated (service-level, 250 series): retain 1 year
    365 days × 250 × 2,880 samples/day × 2 bytes = 525.6 MB
    At $0.023/GB: $0.012/month

  vs retaining pod-level for 1 year:
    365 days × 5M × 2,880 × 2 bytes = 10.512 TB = 10,512 GB
    At $0.023/GB: $241.78/month storage alone

Total with downsampling strategy: $4.65/month vs $241.78/month
Savings: 98% on long-term storage
```

---

## Debugging

**How to find cardinality and volume problems in your LGTM stack:**

```bash
# 1. Find the top series-count metrics in Prometheus/Mimir
# (PromQL, run in Grafana Explorer)
# topk(10, count by (__name__)({__name__=~".+"}))
# This query can be expensive on a large TSDB — run against a sample

# 2. Find the highest-cardinality label per metric
# In Grafana Cloud: Metrics > Explore > Cardinality tab
# Self-hosted: use mimirtool
mimirtool analyze prometheus --address=http://localhost:9090 --output=analysis.json

# 3. Find top log volume contributors in Loki
# LogQL in Grafana:
# topk(10, sum by (namespace) (rate({} [1h])))
# This shows which namespaces generate the most log volume

# 4. Find streams with high cardinality in Loki
# Loki exposes stream counts in its /metrics endpoint
kubectl port-forward -n monitoring svc/loki 3100
curl -s localhost:3100/metrics | grep loki_ingester_streams_created_total

# 5. For the 100 GB/day pipeline: estimate daily volume per namespace
# (Requires Loki ruler or recording rules)
# Or parse Loki's /loki/api/v1/series API for stream count

# 6. Identify DEBUG log contributors
kubectl logs <pod> -n <namespace> --tail=1000 | awk '{print $3}' | sort | uniq -c | sort -rn
# If DEBUG is >50% of recent logs, that service is a volume reduction candidate
```

**Three cost-explosion signals:**
1. Loki ingester pod OOMKilled repeatedly: stream count has exceeded available RAM. Add `pod_name` or `request_id` label is usually the cause.
2. Mimir ingester RAM growing unboundedly: new high-cardinality label was added to a frequently scraped metric.
3. S3 costs growing faster than log volume: chunk flush frequency increased due to stream fragmentation (too many unique label combinations causing small chunks that flush frequently).

---

## Checkpoint

**1. What is the formula for Prometheus series count and why does it scale multiplicatively?**
`series_count = Π cardinality(label_i)` — the product of the number of unique values for each label. It is multiplicative because every combination of label values is a separate series. Adding one label multiplies all existing series by that label's cardinality, not adds to them.

**2. A metric has labels: status_code (10 values), method (5 values), service (20 values). What is the series count? If pod_name (200 pods) is added, what is the new series count and cost increase at $0.15/1,000 series/month?**
Before: 10 × 5 × 20 = 1,000 series → $0.15/month.
After: 1,000 × 200 = 200,000 series → 200 × $0.15 = $30/month.
Increase: $29.85/month per metric. For 20 such metrics: $597/month increase from one label change.

**3. A Loki deployment processes 100 GB/day at $0.50/GB (Grafana Cloud). What is the monthly ingest cost? What would it be after a 60% volume reduction (filtering DEBUG logs)?**
Before: 100 × 30 × $0.50 = $1,500/month.
After 60% reduction: 40 GB/day × 30 × $0.50 = $600/month.
Savings: $900/month = $10,800/year.

**4. What are the three axes of observability cost and which tool is dominated by which axis?**
Cardinality (series count) — dominates metrics cost (Mimir/Prometheus). Volume (GB/day ingest) — dominates log cost (Loki). Retention (days stored) — multiplies both. Traces are volume × retention (Tempo).

**5. Why does adding pod_name to Loki stream labels cause more damage than adding it to a Prometheus metric?**
In Prometheus, high cardinality degrades memory and query performance. In Loki, the ingester maintains a chunk buffer for every active stream in memory. Multiplying streams by pod count (500×) multiplies the ingester's active chunk memory by 500×. This causes frequent chunk flushes to S3 (write amplification), ingester OOMKills, and dramatically higher S3 PUT request costs — all compounding simultaneously.

**6. What is downsampling in the context of Mimir, and why does it reduce long-term storage cost so dramatically?**
Downsampling uses recording rules to pre-aggregate high-resolution metrics (5M pod-level series) into coarse-grained aggregates (250 service-level series). The high-res data is retained for a short debugging window (7 days). Long-term trends are served by the aggregated data, which is 20,000× fewer series. Storage cost for 1 year of aggregated data is a small fraction of storing the original high-res data for the same period.
