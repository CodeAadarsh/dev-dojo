# Solution: Commitment Ladder

## The completed recommend.py

```python
#!/usr/bin/env python3
import csv
import json
import os

WORK = os.path.dirname(os.path.abspath(__file__))
USAGE_FILE  = os.path.join(WORK, "usage_data.csv")
PRICING_FILE = os.path.join(WORK, "pricing.json")
OUTPUT_FILE = os.path.join(WORK, "recommendation.json")


def load_usage(filepath):
    with open(filepath) as f:
        return [int(row["instances"]) for row in csv.DictReader(f)]


def compute_savings(usage_hours, commitment, od_rate, ri_rate):
    total_hours = len(usage_hours)
    used_instance_hours = sum(min(v, commitment) for v in usage_hours)
    return used_instance_hours * od_rate - commitment * ri_rate * total_hours


def find_optimal_commitment(usage_hours, od_rate, ri_rate):
    max_usage = max(usage_hours)
    best_c, best_savings = 0, 0.0
    for c in range(1, max_usage + 1):
        s = compute_savings(usage_hours, c, od_rate, ri_rate)
        if s > best_savings:
            best_savings = s
            best_c = c
    return best_c, best_savings


def main():
    with open(PRICING_FILE) as f:
        pricing = json.load(f)

    od_rate  = pricing["on_demand_per_hr"]
    ri_rate  = pricing["ri_1yr_no_upfront_per_hr"]
    be       = pricing["break_even_utilization_1yr"]

    usage = load_usage(USAGE_FILE)
    optimal_c, annual_savings = find_optimal_commitment(usage, od_rate, ri_rate)

    recommendation = {
        "commitment_count":        optimal_c,
        "commitment_type":         "1yr_no_upfront",
        "annual_savings_usd":      round(annual_savings, 2),
        "break_even_utilization":  be,
    }

    with open(OUTPUT_FILE, "w") as f:
        json.dump(recommendation, f, indent=2)

    total_od = sum(usage) * od_rate
    print(f"Optimal commitment: {optimal_c} instances")
    print(f"Annual savings:     ${annual_savings:,.2f}")
    print(f"vs all on-demand:   ${total_od:,.2f}")
    print(f"Break-even util:    {be*100:.0f}%")
    print(f"9th instance util:  {sum(1 for v in usage if v >= 9) / len(usage) * 100:.1f}%")


if __name__ == "__main__":
    main()
```

## Expected output

```
Optimal commitment: 8 instances
Annual savings:     $5,606.40
vs all on-demand:   $17,760.00
Break-even util:    60%
9th instance util:  35.6%
```

## Why C=8, not C=11 (average)

The dataset has two modes:
- **Low season** (days 1-180 and 311-365, 235 days): exactly 8 instances
- **Peak season** (days 181-310, 130 days): exactly 14 instances

The 9th instance is only needed during the 130-day peak:
```
9th instance utilization = 130 × 24 hours / 8760 total hours = 3,120 / 8,760 = 35.6%
```

Break-even utilization = ri_rate / od_rate = 0.120 / 0.200 = **60%**

Since 35.6% < 60%, the 9th instance costs MORE to commit than to leave on-demand:

```python
# Cost of committing 9th instance (marginal analysis):
hours_used = 3120  # hours where actual >= 9
hours_idle = 8760 - 3120  # = 5640 hours where you're paying for unused RI

savings_when_used = hours_used × (od_rate - ri_rate) = 3120 × 0.080 = $249.60
cost_when_idle    = hours_idle × ri_rate              = 5640 × 0.120 = $676.80

net_marginal_savings = $249.60 - $676.80 = -$427.20  ← negative! Don't commit.
```

The 9th instance commitment *loses* $427.20/year. The average-based heuristic would have committed to 11 instances, losing an additional $427.20 × 2 = $854.40/year.

## Visualizing the savings curve

```
  Commitment  Annual Savings
      1        $876.00
      2        $1,752.00
      3        $2,628.00
      4        $3,504.00
      5        $4,380.00
      6        $5,256.00
      7        $5,431.20   ← note: increment shrinks
      8        $5,606.40   ← MAXIMUM ← OPTIMAL
      9        $5,179.20   ← drops!
     10        $4,752.00
     11        $4,324.80
     12        $3,897.60
     13        $3,470.40
     14        $3,043.20
```

The savings function rises from C=1 to C=8, then drops. C=8 is the peak.

## Production notes

1. **Don't commit in month 1**: use on-demand for 2-3 months to establish usage patterns before any commitment.
2. **Use 1-year No-Upfront RI as the first commitment**: no upfront cost, flexibility to let it expire if the workload changes.
3. **Revisit quarterly**: if traffic grows such that the 9th instance consistently runs 70%+, upgrade the commitment.
4. **Compute Savings Plans vs RI**: for Kubernetes (containers that move between instances), Compute Savings Plans offer the same discount with more flexibility (apply across any instance family/size/region). They're often better than EC2 RIs for K8s workloads.
