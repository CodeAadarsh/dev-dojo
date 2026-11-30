#!/usr/bin/env bash
# Plants cost_traffic.csv, scenario notes, starter analysis.py, checker.py.
# analysis.py is preserved on re-run.
set -euo pipefail

WORK="$HOME/.kube-dojo-work/course-47/08-unit-economics-dashboard"
mkdir -p "$WORK"

# ── cost_traffic.csv ──────────────────────────────────────────────────────────
# 12 months of data. Unit cost (cost/$1000 reqs) stays flat Jan-May, then
# regresses sharply in June when the team deploys a full observability stack
# with no sampling. The regression is in the data via cost_notes.
#
# Reference math:
#   Jan-May: cost/$1000-reqs = $0.050 (stable)
#   Jun: cost/$1000-reqs = $0.080 (regression: +60%) ← this is the answer
#   Jun note: "LGTM stack deployed: Mimir+Loki+Tempo with no sampling, full DEBUG logs"
#   Jul-Dec: cost stays elevated at $0.080 (regression never fixed)
#
# The question: which month had the first significant unit cost regression?
# Answer: 2026-06 (June 2026)
# Reason: "lgtm_observability_no_sampling" (from cost_notes field)
cat > "$WORK/cost_traffic.csv" << 'CSVEOF'
month,requests_millions,infra_cost_usd,observability_cost_usd,total_cost_usd,cost_per_1000req_usd,cost_notes
2026-01,10.0,350.00,150.00,500.00,0.050,baseline
2026-02,12.0,420.00,180.00,600.00,0.050,baseline
2026-03,15.0,525.00,225.00,750.00,0.050,baseline
2026-04,18.0,630.00,270.00,900.00,0.050,baseline
2026-05,20.0,700.00,300.00,1000.00,0.050,baseline
2026-06,22.0,770.00,990.00,1760.00,0.080,lgtm_observability_no_sampling
2026-07,25.0,875.00,1125.00,2000.00,0.080,lgtm_observability_no_sampling
2026-08,28.0,980.00,1260.00,2240.00,0.080,lgtm_observability_no_sampling
2026-09,30.0,1050.00,1350.00,2400.00,0.080,lgtm_observability_no_sampling
2026-10,32.0,1120.00,1440.00,2560.00,0.080,lgtm_observability_no_sampling
2026-11,35.0,1225.00,1575.00,2800.00,0.080,lgtm_observability_no_sampling
2026-12,38.0,1330.00,1710.00,3040.00,0.080,lgtm_observability_no_sampling
CSVEOF

# ── scenario notes ─────────────────────────────────────────────────────────────
cat > "$WORK/scenario.md" << 'MDEOF'
# Unit Economics Scenario

A platform team tracks cost-per-1000-requests as their primary FinOps KPI.
The service processes API requests and the team bills usage internally to product teams.

## Cost components

- **infra_cost_usd**: EC2 compute + RDS + S3 (scales linearly with traffic)
- **observability_cost_usd**: Metrics (Mimir) + Logs (Loki) + Traces (Tempo) ingest + storage

## Events timeline

- 2026-01 to 2026-05: Stable baseline. observability stack is Datadog with agent-side sampling.
- 2026-06: Team migrates to self-hosted LGTM stack (Grafana Mimir + Loki + Tempo).
  Configuration: no sampling on logs, full DEBUG level shipped, all traces ingested.
  Observability cost per request nearly triples.
- 2026-07 onwards: Issue not yet addressed.

## Your task (in analysis.py)

1. Compute cost_per_1000req from raw data (verify against the pre-computed column)
2. Identify the month where unit cost first increased by >20% vs the prior 3-month average
3. Report the reason from cost_notes
4. Quantify the monthly waste (how much more are they paying per month than they would
   if unit cost had stayed at baseline?)
MDEOF

# ── starter analysis.py (preserved on re-run) ─────────────────────────────────
if [ ! -f "$WORK/analysis.py" ]; then
cat > "$WORK/analysis.py" << 'PYEOF'
#!/usr/bin/env python3
"""
analysis.py — compute unit economics and identify the cost regression.

Usage:
    cd ~/.kube-dojo-work/course-47/08-unit-economics-dashboard
    python3 analysis.py
    python3 checker.py
    bash courses/course-47-finops-cloud-cost/challenges/08-unit-economics-dashboard/verify.sh

Output: dashboard.json with:
  {
    "unit_costs": {"2026-01": 0.050, "2026-02": 0.050, ...},
    "regression_month": "2026-06",
    "regression_reason": "lgtm_observability_no_sampling",
    "baseline_cost_per_1000req": 0.050,
    "regressed_cost_per_1000req": 0.080,
    "monthly_waste_usd": 660.00
  }
"""
import csv
import json
import os

WORK = os.path.dirname(os.path.abspath(__file__))
DATA_FILE   = os.path.join(WORK, "cost_traffic.csv")
OUTPUT_FILE = os.path.join(WORK, "dashboard.json")

REGRESSION_THRESHOLD = 0.20  # >20% increase in unit cost vs prior 3-month average


def compute_unit_cost(total_cost_usd, requests_millions):
    """Return cost per 1000 requests."""
    raise NotImplementedError("compute_unit_cost: total_cost / (requests_millions * 1000)")


def find_regression(unit_costs_by_month):
    """
    Return (regression_month, baseline_avg) where:
      - baseline_avg = average unit cost of months BEFORE the regression
      - regression_month = first month where unit_cost > baseline_avg * (1 + REGRESSION_THRESHOLD)

    Use a rolling 3-month average as the baseline for each month's comparison.
    """
    raise NotImplementedError(
        "find_regression:\n"
        "  For each month i (starting from index 3):\n"
        "    baseline = avg of unit_costs[i-3 : i]\n"
        "    if unit_costs[i] > baseline * (1 + REGRESSION_THRESHOLD): return month_i, baseline\n"
        "  Return None, None if no regression found"
    )


def main():
    rows = []
    with open(DATA_FILE) as f:
        for row in csv.DictReader(f):
            rows.append(row)

    raise NotImplementedError(
        "Complete main():\n"
        "1. For each row, compute cost_per_1000req = total_cost / (requests_millions * 1000)\n"
        "2. Build dict: unit_costs = {month: cost_per_1000req}\n"
        "3. Call find_regression(unit_costs) → regression_month, baseline_avg\n"
        "4. Find the row for regression_month, get its cost_notes → regression_reason\n"
        "5. Compute monthly_waste: (regressed - baseline) * requests_millions * 1000 for regression month\n"
        "6. Write dashboard.json"
    )


if __name__ == "__main__":
    main()
PYEOF
fi

# ── checker.py (always refreshed) ────────────────────────────────────────────
cat > "$WORK/checker.py" << 'PYEOF'
#!/usr/bin/env python3
"""
checker.py — validates dashboard.json from analysis.py.

Reference:
  Baseline unit cost (Jan-May avg): $0.050/1000req
  Regression month: 2026-06
  Regression reason: lgtm_observability_no_sampling
  Monthly waste at regression: (0.080 - 0.050) × 22M × 1000 / 1000 = $660/month
    = (0.080 - 0.050) × 22,000 = $660
"""
import json
import os
import sys

WORK = os.path.dirname(os.path.abspath(__file__))
OUTPUT_FILE = os.path.join(WORK, "dashboard.json")

EXPECTED_REGRESSION_MONTH  = "2026-06"
EXPECTED_REGRESSION_REASON = "lgtm_observability_no_sampling"
EXPECTED_BASELINE           = 0.050
EXPECTED_REGRESSED          = 0.080
EXPECTED_WASTE              = 660.00  # monthly waste at regression month

def fail(msg):
    print(f"  FAIL  {msg}")
    return False

def ok(msg):
    print(f"  ok    {msg}")
    return True

try:
    with open(OUTPUT_FILE) as f:
        dash = json.load(f)
except FileNotFoundError:
    print("dashboard.json not found — run analysis.py first.")
    sys.exit(1)
except json.JSONDecodeError as e:
    print(f"dashboard.json is not valid JSON: {e}")
    sys.exit(1)

rm = dash.get("regression_month", "")
rr = dash.get("regression_reason", "")
bl = dash.get("baseline_cost_per_1000req", 0)
rg = dash.get("regressed_cost_per_1000req", 0)
wt = dash.get("monthly_waste_usd", 0)

results = []

if rm == EXPECTED_REGRESSION_MONTH:
    results.append(ok(f"regression_month: {rm}"))
else:
    results.append(fail(f"regression_month: '{rm}'  (expected '{EXPECTED_REGRESSION_MONTH}')"))

if rr == EXPECTED_REGRESSION_REASON:
    results.append(ok(f"regression_reason: {rr}"))
else:
    results.append(fail(f"regression_reason: '{rr}'  (expected '{EXPECTED_REGRESSION_REASON}')"))

if abs(float(bl) - EXPECTED_BASELINE) <= 0.005:
    results.append(ok(f"baseline_cost_per_1000req: ${float(bl):.4f}"))
else:
    results.append(fail(f"baseline_cost_per_1000req: ${float(bl):.4f}  (expected ~${EXPECTED_BASELINE:.3f})"))

if abs(float(rg) - EXPECTED_REGRESSED) <= 0.005:
    results.append(ok(f"regressed_cost_per_1000req: ${float(rg):.4f}"))
else:
    results.append(fail(f"regressed_cost_per_1000req: ${float(rg):.4f}  (expected ~${EXPECTED_REGRESSED:.3f})"))

waste_lo = EXPECTED_WASTE * 0.85
waste_hi = EXPECTED_WASTE * 1.15
if waste_lo <= float(wt) <= waste_hi:
    results.append(ok(f"monthly_waste_usd: ${float(wt):,.2f}  (expected ~${EXPECTED_WASTE:,.2f})"))
else:
    results.append(fail(f"monthly_waste_usd: ${float(wt):,.2f}  (expected ${waste_lo:,.2f}–${waste_hi:,.2f})"))

if all(results):
    annual_waste = EXPECTED_WASTE * 7  # 7 months (Jun-Dec)
    print(f"\n  Annual waste (Jun-Dec, if not fixed): ${annual_waste:,.2f}")
    print(f"  Fix: add Alloy sampling + drop DEBUG logs → saves 60-78% of observability cost")
    print("\nAll checks passed. Run verify.sh to get the flag.")
    sys.exit(0)
else:
    print("\nSome checks failed. Re-read scenario.md and cost_traffic.csv.")
    sys.exit(1)
PYEOF

echo
echo "Work directory : $WORK"
echo "Files:"
echo "  cost_traffic.csv  — 12 months of cost + traffic data"
echo "  scenario.md       — context and your tasks"
echo "  analysis.py       — YOUR script to implement"
echo "  checker.py        — validates dashboard.json"
echo
echo "Quick start:"
echo "  cd $WORK && head -4 cost_traffic.csv"
echo "  python3 analysis.py && python3 checker.py"
