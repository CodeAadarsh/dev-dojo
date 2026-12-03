# Commitment Ladder

After six months on-demand, your infrastructure costs have stabilized enough for a Reserved Instance analysis. You have 365 days of hourly instance counts for the `payment-service` cluster. The question: how many instances should you commit to, and for how long?

A junior engineer suggests: "Just commit to our average usage — that's about 10 instances." You pull out the data to check whether that advice is actually optimal.

## Work directory

```
~/.kube-dojo-work/course-47/04-commitment-ladder/
├── usage_data.csv     ← 365 days × 24 hours = 8,760 hourly instance counts
├── pricing.json       ← on-demand and RI pricing
├── recommend.py       ← YOUR script to complete
└── checker.py         ← validates your recommendation
```

## Pricing (illustrative AWS us-east-1 2026 prices)

```json
{
  "instance_type": "m5.xlarge",
  "on_demand_per_hr": 0.200,
  "ri_1yr_no_upfront_per_hr": 0.120,
  "ri_3yr_no_upfront_per_hr": 0.080,
  "break_even_utilization_1yr": 0.60,
  "break_even_utilization_3yr": 0.40,
  "note": "break_even = ri_rate / od_rate — commit only if usage >= this fraction of time"
}
```

## usage_data.csv format

```
timestamp,instances
2026-01-01T00:00:00Z,8
2026-01-01T01:00:00Z,8
...
2026-07-01T00:00:00Z,14
...
```

## Mission

Complete `recommend.py` to:

1. Load `usage_data.csv`
2. For each potential commitment level C (1 to max_usage), compute annual savings vs all on-demand:

```
savings(C) = Σ_all_hours [ min(actual_usage_h, C) × od_rate ]  -  C × ri_rate × 8760
```

3. Find the C that **maximizes savings** (the optimal commitment level)
4. Write `recommendation.json`:

```json
{
  "commitment_count": 8,
  "commitment_type": "1yr_no_upfront",
  "annual_savings_usd": 5606.40,
  "break_even_utilization": 0.60
}
```

## The commitment savings formula — explained

For each hour h:
- **Without RI**: pay `actual(h) × od_rate`
- **With C committed**: pay `C × ri_rate + max(actual(h) - C, 0) × od_rate`
  - The C committed instances always cost `ri_rate` (you're locked in)
  - Instances above C cost on-demand

Annual savings of committing to C:
```
savings(C) = Σ_h [actual(h) × od_rate]  -  Σ_h [C × ri_rate + max(actual(h)-C, 0) × od_rate]
           = Σ_h [actual(h) × od_rate - max(actual(h)-C, 0) × od_rate]  -  C × ri_rate × 8760
           = Σ_h [min(actual(h), C) × od_rate]  -  C × ri_rate × 8760
```

**Key insight**: an additional instance is worth committing only if it's used for more than `break_even = ri_rate / od_rate = 0.120/0.200 = 60%` of all hours. If the N-th instance runs less than 60% of the time, committing it costs more than it saves.

## The junior engineer's mistake

"Average usage of ~10 instances" sounds reasonable, but averages are misleading:
- 8 instances run 100% of the time and 6 extra run 35.6% of the time (peak season only), so the *average* is 8 + 6×0.356 ≈ 10.
- But the 9th instance only runs 35.6% of the time — below the 60% break-even.
- Committing to 10 instances costs more than committing to 8.

The correct approach: maximize `savings(C)` over all C, not match commitment to average.

## Verify checks

`verify.sh` checks:
1. `recommend.py` runs without error
2. `recommendation.json` has the four required keys
3. `commitment_count` is within ±2 of the reference optimal
4. `annual_savings_usd` is within ±15% of the reference

```bash
bash courses/course-47-finops-cloud-cost/challenges/04-commitment-ladder/verify.sh
```

## The commitment ladder

The FinOps commitment ladder (from zero commitment to maximum discount):

| Step | Product | Discount | Lock-in | Risk |
|------|---------|----------|---------|------|
| 0 | On-demand | 0% | None | None |
| 1 | 1-yr No-Upfront RI | ~40% | 1 year, hourly rate | Low |
| 2 | 1-yr Partial-Upfront RI | ~44% | 1 year + upfront | Medium |
| 3 | 1-yr All-Upfront RI | ~46% | 1 year, all upfront | Medium |
| 4 | 3-yr No-Upfront RI | ~60% | 3 years, hourly rate | High |
| 5 | 3-yr All-Upfront RI | ~66% | 3 years, all upfront | Very High |
| 6 | Savings Plans (Compute) | up to 66% | 1-3 years, flexible | Lower than RI |

For this challenge, use **1-yr No-Upfront RI** (Step 1). It has no upfront payment risk and is the most common first commitment.
