# Cardinality Explosion

A team added `pod_name` to their latency histogram during a production debugging session in January. By February, Grafana Cloud sent an alert: "Active series exceeded 5M on your account." The bill had jumped from $1.20/month to $750/month in cardinality costs alone. The dashboard took 45 seconds to load.

This is the cardinality explosion problem: Prometheus series count is the product of label cardinalities, not their sum. One high-cardinality label multiplies the entire metric's series count.

## Work directory

```
~/.kube-dojo-work/course-47/06-cardinality-explosion/
├── metrics_defs.json  ← 4 metric definitions with label cardinalities
├── analysis.py        ← YOUR script to implement
└── checker.py         ← validates answers.json
```

## The dataset

`metrics_defs.json` contains 4 metrics. Each metric has a set of labels with their cardinalities (number of unique values).

**Series count formula:**
```
series_count(metric) = Π cardinality(label_i)   for all labels i
                     = label1_cardinality × label2_cardinality × ...
```

Example: a metric with labels `{env: 3, service: 10, status: 5}` = 3 × 10 × 5 = **150 series**.

## Mission

Complete `analysis.py` to:

1. Load `metrics_defs.json`
2. For each metric, compute its series count (product of label cardinalities)
3. Identify the metric with the highest series count → `offending_metric`
4. Within that metric, identify the label with the highest cardinality → `offending_label`
5. Sum all series counts → `total_series`
6. Compute `series_magnitude = floor(log10(total_series))`
7. Write `answers.json`:

```json
{
  "offending_metric": "metric_name",
  "offending_label":  "label_name",
  "series_count_per_metric": {
    "http_requests_total": 10000,
    "http_request_duration_seconds": 5000000,
    "cache_hits_total": 6,
    "db_query_duration_seconds": 30000
  },
  "total_series": 5040006,
  "series_magnitude": 6
}
```

## Cardinality math walkthrough

For `http_requests_total` with labels `{method: 5, status_code: 20, path: 100}`:
```
series = 5 × 20 × 100 = 10,000 series
```

If someone adds a `pod_name` label with 500 values (one per replica):
```
series = 5 × 20 × 100 × 500 = 5,000,000 series  ← 500× increase!
```

At Grafana Cloud pricing (~$0.15/million active series/month):
```
Before pod_name: 10,000 / 1,000,000 × $0.15 = $0.0015/month
After pod_name:  5,000,000 / 1,000,000 × $0.15 = $0.75/month per metric
```

For this team with 500 pods across all services and 20 histogram metrics with the same label: 100M series → $15/month. Manageable but growing. At 2000 pods: $60/month. The real cost is query performance: querying 5M series for a dashboard takes 10–45 seconds.

## Verify checks

`verify.sh` checks:
1. `analysis.py` runs without error
2. `answers.json` has the five required keys
3. `offending_metric` matches exactly
4. `offending_label` matches exactly
5. `total_series` within 1% of expected
6. `series_magnitude` matches exactly

```bash
bash courses/course-47-finops-cloud-cost/challenges/06-cardinality-explosion/verify.sh
```

## Why cardinality is a silent cost killer

The issue compounds with Prometheus histograms: a histogram metric actually creates `n_labels_product × n_buckets + 2` series (for the `_bucket`, `_count`, and `_sum` series). With 15 buckets:
```
5,000,000 × (15 + 2) = 85,000,000 effective series
```

This is why the Prometheus community rule says: **never put a high-cardinality label (pod_name, user_id, request_id) on a histogram**. Use a counter to count per-pod, and a histogram only for the aggregate latency distribution.

## Real-world fixes

```yaml
# WRONG: adds pod_name to histogram
- record: http_request_duration_seconds
  labels:
    method: "{{ $labels.method }}"
    pod_name: "{{ $labels.pod_name }}"   # ← remove this

# RIGHT: aggregate histogram by method+status only
# If you need per-pod debugging, use an exemplar (Prometheus exemplars attach
# a trace_id to individual measurements without inflating cardinality)
```

Prometheus relabeling to drop high-cardinality labels before ingestion:
```yaml
# In Prometheus scrape config or Alloy pipeline stage:
metric_relabel_configs:
  - source_labels: [__name__]
    regex: 'http_request_duration_seconds.*'
    action: labelmap
    replacement: ''
  - regex: 'pod_name'    # drop pod_name from all metrics
    action: labeldrop
```
