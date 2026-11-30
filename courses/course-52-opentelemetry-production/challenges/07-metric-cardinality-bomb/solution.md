# Solution: Metric Cardinality Bomb

## Finding the Flag

```bash
kubectl get configmap cardinality-incident-report -n dojo-otel \
  -o jsonpath='{.metadata.annotations.dojo\.incident/flag}'
# KUBE{high_cardinality_user_id_label_crushes_prometheus}
```

## Root Cause

The `transform/add-user-id` processor in `otel-collector-cardinality-config` sets `user_id` and `user_email` as metric datapoint attributes:

```yaml
transform/add-user-id:
  metric_statements:
    - context: datapoint
      statements:
        - set(attributes["user_id"], resource.attributes["enduser.id"])
        - set(attributes["user_email"], resource.attributes["enduser.email"])
```

When these attributes flow to the Prometheus exporter, they become Prometheus labels — creating one time series per unique `(user_id, user_email)` combination.

## The Fix

Replace the transform processor with an attributes processor that deletes high-cardinality fields:

```yaml
processors:
  attributes/drop-high-cardinality:
    actions:
    - key: user_id
      action: delete
    - key: user_email
      action: delete
  batch:
    timeout: 1s

service:
  pipelines:
    metrics:
      receivers: [otlp]
      processors: [attributes/drop-high-cardinality, batch]
      exporters: [prometheus]
```

## Cardinality Rules of Thumb

| Label | Cardinality | Safe for metrics? |
|-------|-------------|-------------------|
| `http.method` | 5-10 values | Yes |
| `http.route` | 50-200 routes | Yes |
| `http.response.status_code` | ~10 values | Yes |
| `service.name` | 10-100 services | Yes |
| `k8s.pod.name` | 10-1000 pods | Caution |
| `user_id` | 10K–10M | Never |
| `session_id` | 10K–10M | Never |
| `trace_id` | Unbounded | Never |
| `request_id` | Unbounded | Never |

## Detection

Prometheus cardinality alerts:
```yaml
- alert: HighCardinalityMetric
  expr: count(count by(__name__)(up)) > 100000
  annotations:
    summary: "More than 100K active time series"
```

Prometheus's TSDB status page at `/-/tsdb-status` shows the highest-cardinality metrics and their contributing labels.
