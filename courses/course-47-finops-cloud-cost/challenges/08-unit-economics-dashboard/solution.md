# Solution: Unit Economics Dashboard

## The completed analysis.py

```python
#!/usr/bin/env python3
import csv
import json
import os

WORK = os.path.dirname(os.path.abspath(__file__))
DATA_FILE   = os.path.join(WORK, "cost_traffic.csv")
OUTPUT_FILE = os.path.join(WORK, "dashboard.json")

REGRESSION_THRESHOLD = 0.20


def compute_unit_cost(total_cost_usd, requests_millions):
    return total_cost_usd / (requests_millions * 1000)


def find_regression(monthly_data):
    months = [row["month"] for row in monthly_data]
    unit_costs = {row["month"]: row["unit_cost"] for row in monthly_data}

    for i in range(3, len(months)):
        prior_three = [unit_costs[months[j]] for j in range(i-3, i)]
        baseline = sum(prior_three) / 3
        if unit_costs[months[i]] > baseline * (1 + REGRESSION_THRESHOLD):
            return months[i], baseline

    return None, None


def main():
    rows = []
    with open(DATA_FILE) as f:
        for row in csv.DictReader(f):
            rows.append({
                "month":          row["month"],
                "requests_m":     float(row["requests_millions"]),
                "total_cost":     float(row["total_cost_usd"]),
                "unit_cost":      compute_unit_cost(float(row["total_cost_usd"]),
                                                    float(row["requests_millions"])),
                "cost_notes":     row["cost_notes"],
            })

    unit_costs_by_month = {r["month"]: r["unit_cost"] for r in rows}
    regression_month, baseline_avg = find_regression(rows)

    if not regression_month:
        print("No regression found in the data.")
        return

    regression_row = next(r for r in rows if r["month"] == regression_month)
    regressed_cost = regression_row["unit_cost"]
    waste = (regressed_cost - baseline_avg) * regression_row["requests_m"] * 1000

    dashboard = {
        "unit_costs": {r["month"]: round(r["unit_cost"], 4) for r in rows},
        "regression_month": regression_month,
        "regression_reason": regression_row["cost_notes"],
        "baseline_cost_per_1000req": round(baseline_avg, 4),
        "regressed_cost_per_1000req": round(regressed_cost, 4),
        "monthly_waste_usd": round(waste, 2),
    }

    with open(OUTPUT_FILE, "w") as f:
        json.dump(dashboard, f, indent=2)

    print(f"Regression detected: {regression_month}")
    print(f"Baseline unit cost:  ${baseline_avg:.4f}/1000-reqs")
    print(f"Regressed unit cost: ${regressed_cost:.4f}/1000-reqs")
    print(f"Monthly waste:       ${waste:,.2f}")
    print(f"Reason:              {regression_row['cost_notes']}")


if __name__ == "__main__":
    main()
```

## Expected output

```
Regression detected: 2026-06
Baseline unit cost:  $0.0500/1000-reqs
Regressed unit cost: $0.0800/1000-reqs
Monthly waste:       $660.00
Reason:              lgtm_observability_no_sampling
```

## The root cause breakdown

June 2026: team migrated from Datadog (agent-side sampling, controlled cost) to self-hosted LGTM stack (Mimir + Loki + Tempo) without configuring any sampling.

```
January baseline (Datadog, 10M requests):
  infra: $350   observability: $150   total: $500   unit: $0.050/1000req

June (LGTM no-sample, 22M requests):
  infra: $770   observability: $990   total: $1,760   unit: $0.080/1000req
  expected infra growth: 10M → 22M = 2.2× → $350 × 2.2 = $770 ✓ (normal)
  observability regression: $150/10M × 22M = $330 expected, actual = $990 → 3× worse
  
  observability cost multiplier = $990 / $330 = 3×
  cause: DEBUG logs + all traces + no sampling = 3× more data than Datadog's sampled pipeline
```

The infra cost scaled normally (linear with traffic). The observability cost tripled relative to traffic. The unit economics dashboard surfaced this immediately.

## The fix

Three Alloy pipeline changes (see Module 6 for full details):
```river
// 1. Drop DEBUG logs
stage.match {
  selector = `{level="DEBUG"}` 
  action = "drop"
}

// 2. Sample traces at 10%  
otelcol.processor.probabilistic_sampler "traces" {
  sampling_percentage = 10
}

// 3. Use recording rules for metrics cardinality reduction
// (Move from raw histograms to aggregated recording rules in Mimir)
```

Expected result after fix:
```
Observability cost: $990 × 0.25 = $248  (75% reduction)
New unit cost: ($770 + $248) / (22,000) = $0.046/1000-reqs
                                        ← BETTER than the Datadog baseline!
```

## Unit economics as an alert

The unit cost regression should trigger an automated alert:

```yaml
# Grafana alerting rule (PromQL-style)
- alert: UnitCostRegression
  expr: |
    (
      sum(rate(infra_cost_total[30d])) + sum(rate(observability_cost_total[30d]))
    ) / sum(rate(api_requests_total[30d])) * 1000
    > 
    avg_over_time(unit_cost_per_1000req[90d]) * 1.20
  for: 3d
  annotations:
    summary: "Unit cost regressed >20% vs 90-day rolling average"
    runbook: "https://wiki.internal/finops/unit-cost-regression"
```

This alert would have fired on June 3rd — before the month-end bill arrived.
