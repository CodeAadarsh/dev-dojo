# Challenge 07: Metric Cardinality Bomb

## Scenario

Prometheus OOMed overnight and your on-call rotation is burning. The culprit: a recent OTel Collector config change added `user_id` and `user_email` as metric labels on the `http_server_request_total` counter. With 1.2M active users, this created 1.2M distinct Prometheus time series — 400x the previous cardinality.

Two ConfigMaps have been deployed in `dojo-otel` as part of this scenario:
- `otel-collector-cardinality-config` — the OTel Collector config with the violation
- `cardinality-incident-report` — the incident post-mortem

## Setup

```bash
bash setup.sh
```

## Your Task

1. Find both ConfigMaps:

```bash
kubectl get configmap -n dojo-otel -l challenge=metric-cardinality-bomb
```

2. Read the OTel Collector config and identify the high-cardinality labels:

```bash
kubectl get configmap otel-collector-cardinality-config -n dojo-otel \
  -o jsonpath='{.data.config\.yaml}'
```

3. Read the incident report ConfigMap — including its annotations:

```bash
kubectl get configmap cardinality-incident-report -n dojo-otel -o yaml
```

4. Find the flag in the annotations.

## Background

Prometheus cardinality is determined by the number of unique label value combinations. A metric with:
- `method` (5 values: GET/POST/PUT/PATCH/DELETE)
- `route` (50 routes)
- `status` (10 status codes)

Has cardinality 5 × 50 × 10 = 2,500 time series.

Add `user_id` with 1,000,000 unique values:
Cardinality becomes 2,500 × 1,000,000 = **2.5 billion time series**.

Prometheus stores each time series as a WAL entry and in-memory chunks. At ~100 bytes/series, 2.5B series = 250 GB. It OOMs every restart.

## The Fix

Remove high-cardinality attributes from metrics. User-level analytics belong in traces and logs, not metrics. The OTel Collector fix:

```yaml
processors:
  attributes/drop-high-cardinality:
    actions:
    - key: user_id
      action: delete
    - key: user_email
      action: delete
```

Or use the `filter` processor to delete attributes matching a pattern.
