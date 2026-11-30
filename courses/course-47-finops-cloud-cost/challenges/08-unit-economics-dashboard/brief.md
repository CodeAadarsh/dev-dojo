# Unit Economics Dashboard

A platform team reports: "Infrastructure costs are up 76% month-over-month in June. But traffic only grew 10%. Something is wrong."

The FinOps principle: **cost must be measured per unit of value, not in absolute terms**. A 76% cost increase on a 10% traffic increase means unit cost (cost/request) has degraded. This is the signal — not the absolute number.

Your job: given 12 months of cost and traffic data, build the unit economics dashboard, identify when unit cost regressed, and diagnose why.

## Work directory

```
~/.kube-dojo-work/course-47/08-unit-economics-dashboard/
├── cost_traffic.csv  ← 12 months of cost + request volume data
├── scenario.md       ← timeline of infrastructure events
├── analysis.py       ← YOUR script to implement
└── checker.py        ← validates dashboard.json
```

## cost_traffic.csv structure

```
month,requests_millions,infra_cost_usd,observability_cost_usd,total_cost_usd,cost_per_1000req_usd,cost_notes
2026-01,10.0,350.00,150.00,500.00,0.050,baseline
2026-06,22.0,770.00,990.00,1760.00,0.080,lgtm_observability_no_sampling
...
```

Note: `cost_per_1000req_usd` is pre-computed in the CSV. Your script should re-derive it from `total_cost_usd` and `requests_millions` and verify it matches.

## Unit cost formula

```
cost_per_1000req = total_cost_usd / (requests_millions × 1,000)
```

Example for January:
```
cost_per_1000req = $500.00 / (10.0 × 1,000) = $500 / 10,000 = $0.050/1000-reqs
```

## Mission

Complete `analysis.py` to:

1. Load `cost_traffic.csv` and compute `cost_per_1000req` for each month
2. Find the **first month** where unit cost increased by **>20%** vs the prior 3-month rolling average → `regression_month`
3. Record the `cost_notes` for that month → `regression_reason`
4. Compute baseline (Jan-May avg) and regressed (Jun) unit costs
5. Compute **monthly waste** = (regressed_cost - baseline_cost) × requests (how much extra was paid due to the regression)
6. Write `dashboard.json`

## Regression detection algorithm

```python
months = sorted(unit_costs.keys())
for i in range(3, len(months)):
    baseline = avg(unit_costs[months[i-3]], unit_costs[months[i-2]], unit_costs[months[i-1]])
    if unit_costs[months[i]] > baseline × 1.20:
        return months[i], baseline
```

## What "monthly waste" means

If unit cost was $0.050 at baseline and regressed to $0.080 in June at 22M requests:
```
waste = (0.080 - 0.050) × 22,000  [= 22M × 1000 to convert to 1000-req units]
      = 0.030 × 22,000
      = $660 wasted in June alone
```

Annualized over 7 months (Jun-Dec): $660 × 7 = $4,620 wasted because observability costs were left untuned.

## Verify checks

`verify.sh` checks:
1. `analysis.py` runs without error
2. `regression_month` is exactly `"2026-06"`
3. `regression_reason` is exactly `"lgtm_observability_no_sampling"`
4. `baseline_cost_per_1000req` within $0.005 of $0.050
5. `regressed_cost_per_1000req` within $0.005 of $0.080
6. `monthly_waste_usd` within ±15% of $660

```bash
bash courses/course-47-finops-cloud-cost/challenges/08-unit-economics-dashboard/verify.sh
```

## Why unit economics is the right FinOps KPI

Absolute cost always grows with a healthy business (more users = more infrastructure). Measuring absolute cost creates perverse incentives: a team that cuts infrastructure but also cuts traffic looks like a "cost winner."

Unit cost (cost/request, cost/user, cost/GB-processed) decouples cost efficiency from business growth. A team that serves 3× the traffic at 2× the cost has *improved* their unit economics by 33%.

The KPIs that matter:
```
cost_per_request     = infra_cost / monthly_requests
cost_per_user        = total_cost / monthly_active_users
cost_per_gb_ingested = pipeline_cost / gb_processed_per_month  ← directly relevant to LGTM pipelines
```

For the LGTM log pipeline at SAP (100 GB/day):
```
cost_per_gb_ingested = $1,500/month / (100 GB/day × 30 days)
                     = $1,500 / 3,000 GB
                     = $0.50/GB  ← this is the metric to track over time
```

If new services onboard and cost_per_gb stays flat, the pipeline is scaling efficiently. If cost_per_gb rises, something changed (more cardinality, more retention, less sampling) that needs investigation.
