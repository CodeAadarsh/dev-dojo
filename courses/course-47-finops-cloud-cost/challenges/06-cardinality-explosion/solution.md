# Solution: Cardinality Explosion

## The completed analysis.py

```python
#!/usr/bin/env python3
import json
import math
import os

WORK = os.path.dirname(os.path.abspath(__file__))
DEFS_FILE   = os.path.join(WORK, "metrics_defs.json")
OUTPUT_FILE = os.path.join(WORK, "answers.json")


def series_count(metric):
    count = 1
    for label_info in metric["labels"].values():
        count *= label_info["cardinality"]
    return count


def find_offending_label(metric):
    return max(metric["labels"].items(), key=lambda kv: kv[1]["cardinality"])[0]


def main():
    with open(DEFS_FILE) as f:
        data = json.load(f)

    metrics = data["metrics"]
    counts = {}

    for m in metrics:
        counts[m["name"]] = series_count(m)

    offending_metric = max(counts, key=counts.__getitem__)
    offending_metric_obj = next(m for m in metrics if m["name"] == offending_metric)
    offending_label = find_offending_label(offending_metric_obj)
    total_series = sum(counts.values())
    magnitude = int(math.floor(math.log10(total_series)))

    answers = {
        "offending_metric": offending_metric,
        "offending_label":  offending_label,
        "series_count_per_metric": counts,
        "total_series": total_series,
        "series_magnitude": magnitude,
    }

    with open(OUTPUT_FILE, "w") as f:
        json.dump(answers, f, indent=2)

    print(f"Offending metric: {offending_metric}")
    print(f"Offending label:  {offending_label}")
    print(f"Series per metric:")
    for name, count in sorted(counts.items(), key=lambda x: -x[1]):
        print(f"  {name}: {count:,}")
    print(f"Total series:     {total_series:,}")
    print(f"Magnitude:        10^{magnitude}")


if __name__ == "__main__":
    main()
```

## Expected output

```
Offending metric: http_request_duration_seconds
Offending label:  pod_name
Series per metric:
  http_request_duration_seconds: 5,000,000
  db_query_duration_seconds: 30,000
  http_requests_total: 10,000
  cache_hits_total: 6
Total series:     5,040,006
Magnitude:        10^6
```

## The cardinality math

| Metric | Labels | Cardinalities | Series Count |
|--------|--------|---------------|-------------|
| `http_requests_total` | method, status_code, path | 5 × 20 × 100 | 10,000 |
| `http_request_duration_seconds` | method, status_code, path, **pod_name** | 5 × 20 × 100 × **500** | **5,000,000** |
| `cache_hits_total` | cache_type, outcome | 3 × 2 | 6 |
| `db_query_duration_seconds` | query_hash, db_name | 10,000 × 3 | 30,000 |
| **Total** | | | **5,040,006** |

The `pod_name` label added a 500× multiplier to `http_request_duration_seconds`. Without it, the metric would be 10,000 series. With it: 5,000,000.

## Production fixes

**Option 1: Remove pod_name from the histogram (preferred)**

The pod_name label was added for debugging. For production metrics, aggregate across pods.

```yaml
# Prometheus metric_relabel_configs (in scrape config or Alloy):
- regex: 'pod_name'
  action: labeldrop
```

**Option 2: Use recording rules to pre-aggregate**

```yaml
# Mimir/Prometheus recording rule:
- record: http_request_duration_seconds:pod_aggregated
  expr: sum(http_request_duration_seconds) without (pod_name)
```

This creates an aggregated version without pod_name. Dashboards use the recording rule (fast), and per-pod debugging uses raw metrics (slow, temporary).

**Option 3: Exemplars for per-request tracing**

Instead of `pod_name` in labels, attach trace IDs as Prometheus exemplars:

```go
// In application code — attaches trace_id as exemplar, not as label
histogram.With(labels).ObserveWithExemplar(latency, prometheus.Labels{
    "trace_id": traceID,
    "pod_name": podName,  // in exemplar, not in label set
})
```

Exemplars are attached to individual measurements without multiplying the series count.

## The db_query_duration problem

Note that `db_query_duration_seconds` uses `query_hash` with cardinality 10,000. This is also a cardinality anti-pattern — unique query hashes are unbounded and grow with schema evolution. The right fix: replace `query_hash` with `query_normalized` (a normalized, truncated form of the query) with bounded cardinality (~50-100 unique normalized queries).
