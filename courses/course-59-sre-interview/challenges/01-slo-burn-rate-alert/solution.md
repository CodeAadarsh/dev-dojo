# Solution — SLO Burn Rate Alerting

## The PrometheusRule

```yaml
apiVersion: monitoring.coreos.com/v1
kind: PrometheusRule
metadata:
  name: sre-slo-burn-rate
  namespace: dojo-sre-slo
  labels:
    prometheus: kube-prometheus
    role: alert-rules
spec:
  groups:
  - name: slo_burn_rate_alerts
    rules:
    - alert: HighErrorBudgetBurn
      expr: |
        (
          job:request_error_rate:ratio_rate1h{job="sample-api"} > 0.0144
          and
          job:request_error_rate:ratio_rate5m{job="sample-api"} > 0.0144
        )
      for: 1m
      labels:
        severity: critical
      annotations:
        summary: "High error budget burn rate on {{ $labels.job }}"
        description: "Error budget burning at >14.4x. 30-day budget exhausted in <50 hours. Current 1h rate: {{ $value }}"

    - alert: MediumErrorBudgetBurn
      expr: |
        (
          job:request_error_rate:ratio_rate6h{job="sample-api"} > 0.006
          and
          job:request_error_rate:ratio_rate30m{job="sample-api"} > 0.006
        )
      for: 1m
      labels:
        severity: warning
      annotations:
        summary: "Medium error budget burn rate on {{ $labels.job }}"
        description: "Error budget burning at >6x. 30-day budget exhausted in <5 days. Current 6h rate: {{ $value }}"
```

## The Math Explained

For a 99.9% SLO: `1 - SLO = 0.001`

Fast burn threshold: `14.4 × 0.001 = 0.0144`
- At 1.44% error rate, you exhaust the 30-day budget in 50 hours
- This warrants an immediate page (Sev-1)

Slow burn threshold: `6 × 0.001 = 0.006`
- At 0.6% error rate, you exhaust the 30-day budget in 5 days
- This warrants a page (Sev-2) but not immediate emergency

## Why Multi-Window

The `and` operator between the short window (5m/30m) and the long window (1h/6h) is the key:

- A 2-minute traffic spike: passes 5m threshold, fails 1h threshold → no alert
- A sustained 3-hour outage: passes both → alert fires
- A gradual creep over days: passes 6h threshold after sustained degradation, 30m confirms it's current → alert fires

## Apply

```bash
kubectl apply -f solution.yaml
```

Then run `verify.sh`.
