# Challenge 10 — Full Multi-Window SLO System

## Objective

Implement a complete SLO observability system for the `checkout-api` service in namespace `dojo-sre-mwslo`. The system must have:

1. **Four burn rate PrometheusRules** (1h, 6h, 3d, 30d windows)
2. **A Grafana dashboard ConfigMap**

## Setup

Run `setup.sh` to deploy:
- Prometheus with recording rules for `checkout-api` across 5m, 30m, 1h, 6h, 3d, 30d windows
- An Alertmanager instance
- The PrometheusRule CRD

## Recording Rule Metric Names (already deployed)

The setup deploys these recording rules (all with label `job="checkout-api"`):

```
job:request_error_rate:ratio_rate5m
job:request_error_rate:ratio_rate30m
job:request_error_rate:ratio_rate1h
job:request_error_rate:ratio_rate6h
job:request_error_rate:ratio_rate3d
job:request_error_rate:ratio_rate30d
```

## Your Task

### Part 1: PrometheusRules

Create a PrometheusRule named `checkout-api-slo-alerts` in namespace `dojo-sre-mwslo` with four alert rules:

| Alert Name | Windows | Burn Rate | Severity |
|-----------|---------|-----------|----------|
| `CheckoutHighBurn1h` | 1h + 5m | 14.4 × 0.001 = 0.0144 | critical |
| `CheckoutHighBurn6h` | 6h + 30m | 6 × 0.001 = 0.006 | warning |
| `CheckoutMediumBurn3d` | 3d + 6h | 3 × 0.001 = 0.003 | warning |
| `CheckoutSlowBurn30d` | 30d + 3d | 1 × 0.001 = 0.001 | info |

SLO: 99.9% → error budget = 0.001.

### Part 2: Grafana Dashboard ConfigMap

Create a ConfigMap named `checkout-api-slo-dashboard` in namespace `dojo-sre-mwslo` with the key `dashboard.json` containing a valid JSON object (need not be a full Grafana JSON — just a JSON object with at least the key `"title"` set to `"Checkout API SLO"`).

## Verification

`verify.sh` checks:
1. PrometheusRule `checkout-api-slo-alerts` exists
2. All four alert names present
3. All four burn rate thresholds present (0.0144, 0.006, 0.003, 0.001)
4. All four window metrics referenced (ratio_rate1h, ratio_rate6h, ratio_rate3d, ratio_rate30d)
5. ConfigMap `checkout-api-slo-dashboard` with key `dashboard.json` exists and contains valid JSON with `"title": "Checkout API SLO"`
