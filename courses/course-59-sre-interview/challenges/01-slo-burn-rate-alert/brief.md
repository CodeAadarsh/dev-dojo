# Challenge 01 — SLO Burn Rate Alerting

## Objective

Deploy multi-window, multi-burn-rate alerting rules for a sample HTTP API running in Kubernetes. The service has a 99.9% SLO. Write PrometheusRules that fire on both a fast window (1h) and a slow window (6h) using the correct burn rate thresholds.

## Context

Multi-window burn rate alerting is the Google SRE Workbook's recommended approach for SLO-based alerting. It fires only when both a short-term and a long-term window exceed a burn rate threshold, reducing false positives from brief spikes while catching real outages quickly.

For a 99.9% SLO:
- Fast window: 1h + 5m, burn rate threshold = 14.4 (exhausts budget in 50 hours)
- Slow window: 6h + 30m, burn rate threshold = 6 (exhausts budget in 5 days)

## Setup

Run `setup.sh` to deploy:
- Prometheus (prom/prometheus:v2.55.1) in namespace `dojo-sre-slo`
- A sample HTTP API (`nginx:1.27-alpine`) generating a mix of success and error responses
- An Alertmanager instance
- Recording rules for error rate ratio over 5m, 30m, 1h, 6h windows

## Your Task

Create a `PrometheusRule` resource in the `dojo-sre-slo` namespace named `sre-slo-burn-rate` that contains:

1. A `HighErrorBudgetBurn` alert:
   - Fires when BOTH the 1h window AND the 5m window exceed burn rate 14.4 × (1 - 0.999)
   - Severity label: `critical`

2. A `MediumErrorBudgetBurn` alert:
   - Fires when BOTH the 6h window AND the 30m window exceed burn rate 6 × (1 - 0.999)
   - Severity label: `warning`

The recording rules already in the cluster use the metric names:
- `job:request_error_rate:ratio_rate5m`
- `job:request_error_rate:ratio_rate30m`
- `job:request_error_rate:ratio_rate1h`
- `job:request_error_rate:ratio_rate6h`

All have the label `job="sample-api"`.

## Verification

Run `verify.sh` to check your PrometheusRule exists with correct burn rate expressions.

If verification passes, it prints the flag.

## Hints

- For 99.9% SLO: threshold = burn_rate × 0.001 (since 1 - 0.999 = 0.001)
- Fast burn: 14.4 × 0.001 = 0.0144
- Slow burn: 6 × 0.001 = 0.006
- Use `kubectl apply -f` with your PrometheusRule YAML
- The PrometheusRule must be in namespace `dojo-sre-slo`
