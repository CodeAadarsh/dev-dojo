# Solution — Full Multi-Window SLO System

## Part 1: PrometheusRule

```yaml
apiVersion: monitoring.coreos.com/v1
kind: PrometheusRule
metadata:
  name: checkout-api-slo-alerts
  namespace: dojo-sre-mwslo
  labels:
    prometheus: kube-prometheus
    role: alert-rules
spec:
  groups:
  - name: checkout_api_slo_burn_rate
    rules:
    # Fast burn: 1h + 5m, burn rate 14.4 (exhausts budget in 50h)
    - alert: CheckoutHighBurn1h
      expr: |
        (
          job:request_error_rate:ratio_rate1h{job="checkout-api"} > 0.0144
          and
          job:request_error_rate:ratio_rate5m{job="checkout-api"} > 0.0144
        )
      for: 2m
      labels:
        severity: critical
        slo: checkout-api
      annotations:
        summary: "Checkout API: high error budget burn (1h window)"
        description: "Burn rate >14.4x. 30-day budget exhausted in <50 hours."

    # Medium burn: 6h + 30m, burn rate 6 (exhausts budget in 5 days)
    - alert: CheckoutHighBurn6h
      expr: |
        (
          job:request_error_rate:ratio_rate6h{job="checkout-api"} > 0.006
          and
          job:request_error_rate:ratio_rate30m{job="checkout-api"} > 0.006
        )
      for: 2m
      labels:
        severity: warning
        slo: checkout-api
      annotations:
        summary: "Checkout API: medium error budget burn (6h window)"
        description: "Burn rate >6x. 30-day budget exhausted in <5 days."

    # Slow burn: 3d + 6h, burn rate 3 (exhausts budget in 10 days)
    - alert: CheckoutMediumBurn3d
      expr: |
        (
          job:request_error_rate:ratio_rate3d{job="checkout-api"} > 0.003
          and
          job:request_error_rate:ratio_rate6h{job="checkout-api"} > 0.003
        )
      for: 15m
      labels:
        severity: warning
        slo: checkout-api
      annotations:
        summary: "Checkout API: slow error budget burn (3d window)"
        description: "Burn rate >3x. 30-day budget exhausted in <10 days."

    # Baseline: 30d + 3d, burn rate 1 (tracking against SLO exactly)
    - alert: CheckoutSlowBurn30d
      expr: |
        (
          job:request_error_rate:ratio_rate30d{job="checkout-api"} > 0.001
          and
          job:request_error_rate:ratio_rate3d{job="checkout-api"} > 0.001
        )
      for: 1h
      labels:
        severity: info
        slo: checkout-api
      annotations:
        summary: "Checkout API: tracking at or above 1x burn rate (30d window)"
        description: "Error rate at or above SLO threshold over 30 days. Create a ticket."
```

## Part 2: Grafana Dashboard ConfigMap

```yaml
apiVersion: v1
kind: ConfigMap
metadata:
  name: checkout-api-slo-dashboard
  namespace: dojo-sre-mwslo
  labels:
    grafana_dashboard: "1"
data:
  dashboard.json: |
    {
      "title": "Checkout API SLO",
      "uid": "checkout-api-slo",
      "panels": [
        {
          "title": "Error Budget Remaining",
          "type": "gauge",
          "targets": [{"expr": "1 - (job:request_error_rate:ratio_rate30d{job=\"checkout-api\"} / 0.001)"}]
        },
        {
          "title": "Burn Rate 1h",
          "type": "stat",
          "targets": [{"expr": "job:request_error_rate:ratio_rate1h{job=\"checkout-api\"} / 0.001"}]
        },
        {
          "title": "Burn Rate 6h",
          "type": "stat",
          "targets": [{"expr": "job:request_error_rate:ratio_rate6h{job=\"checkout-api\"} / 0.001"}]
        }
      ]
    }
```

## Apply

```bash
kubectl apply -f checkout-api-prometheusrule.yaml
kubectl apply -f checkout-api-dashboard.yaml
bash verify.sh
```
