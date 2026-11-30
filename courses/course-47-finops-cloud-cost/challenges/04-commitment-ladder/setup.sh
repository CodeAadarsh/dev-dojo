#!/usr/bin/env bash
# Plants usage_data.csv, pricing.json, starter recommend.py, checker.py.
# recommend.py is preserved on re-run. All other files are refreshed.
set -euo pipefail

WORK="$HOME/.kube-dojo-work/course-47/04-commitment-ladder"
mkdir -p "$WORK"

# ── generate usage_data.csv via Python ───────────────────────────────────────
python3 << 'PYEOF'
import csv
import os
import datetime

work = os.path.expanduser("~/.kube-dojo-work/course-47/04-commitment-ladder")
outfile = os.path.join(work, "usage_data.csv")

# Dataset design:
# 365 days × 24 hours = 8,760 rows
# Base: 8 instances always running (100% of the time)
# Peak seasons:
#   Days 181-310 (summer peak): 14 instances
#   All other days: 8 instances
#
# Reference analysis (od=$0.200, ri=$0.120):
#   Hours with 8 instances: (180 + 55) days × 24 = 5,640 hours
#   Hours with 14 instances: 130 days × 24 = 3,120 hours
#   Total hours: 8,760
#
#   Break-even utilization for 1yr RI = 0.120/0.200 = 60%
#   Instance 1-8: used 8760/8760 = 100% of hours → commit all 8
#   Instance 9: used 3120/8760 = 35.6% of hours → BELOW 60% → do NOT commit
#   Optimal commitment: 8 instances
#
#   Annual savings at C=8:
#     Σ min(actual,8) = 8 × 8760 = 70,080 instance-hours (actual always ≥ 8)
#     savings(8) = 70080 × 0.200 - 8 × 0.120 × 8760
#               = 14,016 - 8,409.60 = $5,606.40
#
#   Annual savings at C=9 (for comparison):
#     Hours actual ≥ 9: 3120 (summer peak)
#     Σ min(actual,9) = 9×3120 + 8×5640 = 28080 + 45120 = 73200
#     savings(9) = 73200 × 0.200 - 9 × 0.120 × 8760
#               = 14640 - 9460.80 = $5,179.20  ← LESS than C=8
#
#   Average usage = (8×5640 + 14×3120) / 8760 = (45120 + 43680) / 8760 = 10.09
#   The junior engineer's recommendation of "11" is wrong; optimal is 8.

start = datetime.datetime(2026, 1, 1, 0, 0, 0)
rows = []

for day in range(365):
    # days 180-309 (0-indexed) = "summer peak" (days 181-310, 1-indexed)
    if 180 <= day <= 309:
        instances = 14
    else:
        instances = 8
    for hour in range(24):
        ts = start + datetime.timedelta(days=day, hours=hour)
        rows.append([ts.strftime("%Y-%m-%dT%H:%M:%SZ"), instances])

with open(outfile, "w", newline="") as f:
    writer = csv.writer(f)
    writer.writerow(["timestamp", "instances"])
    writer.writerows(rows)

print(f"Generated {len(rows)} rows in usage_data.csv")

# Verify our math
vals = [r[1] for r in rows]
total_hours = len(vals)
od_rate = 0.200
ri_rate = 0.120

def annual_savings(c):
    s = sum(min(v, c) for v in vals) * od_rate - c * ri_rate * total_hours
    return s

best_c = max(range(1, max(vals)+1), key=annual_savings)
print(f"Optimal commitment: {best_c} instances")
print(f"Annual savings at C={best_c}: ${annual_savings(best_c):,.2f}")
print(f"Annual savings at C=9:       ${annual_savings(9):,.2f}")
print(f"Average usage:               {sum(vals)/len(vals):.2f} instances")
PYEOF

# ── pricing.json ──────────────────────────────────────────────────────────────
cat > "$WORK/pricing.json" << 'JSONEOF'
{
  "instance_type": "m5.xlarge",
  "region": "us-east-1",
  "on_demand_per_hr": 0.200,
  "ri_1yr_no_upfront_per_hr": 0.120,
  "ri_3yr_no_upfront_per_hr": 0.080,
  "break_even_utilization_1yr": 0.60,
  "break_even_utilization_3yr": 0.40,
  "note": "Pricing is illustrative. Use these exact figures for the challenge calculation."
}
JSONEOF

# ── starter recommend.py (preserved on re-run) ────────────────────────────────
if [ ! -f "$WORK/recommend.py" ]; then
cat > "$WORK/recommend.py" << 'PYEOF'
#!/usr/bin/env python3
"""
recommend.py — find the optimal RI commitment level from 365 days of usage data.

Usage:
    cd ~/.kube-dojo-work/course-47/04-commitment-ladder
    python3 recommend.py
    cat recommendation.json

Then verify:
    bash courses/course-47-finops-cloud-cost/challenges/04-commitment-ladder/verify.sh
"""
import csv
import json
import os

WORK = os.path.dirname(os.path.abspath(__file__))
USAGE_FILE  = os.path.join(WORK, "usage_data.csv")
PRICING_FILE = os.path.join(WORK, "pricing.json")
OUTPUT_FILE = os.path.join(WORK, "recommendation.json")


def load_usage(filepath):
    """Return a list of integer instance counts (one per hour)."""
    raise NotImplementedError("load_usage: read usage_data.csv, return list of int(row['instances'])")


def compute_savings(usage_hours, commitment, od_rate, ri_rate):
    """
    Annual savings of committing to `commitment` instances.

    Formula:
        savings = Σ min(actual_h, commitment) × od_rate  -  commitment × ri_rate × len(usage_hours)

    Returns a float (USD).
    """
    raise NotImplementedError(
        "compute_savings: implement the commitment savings formula from brief.md"
    )


def find_optimal_commitment(usage_hours, od_rate, ri_rate):
    """Return (optimal_c, max_savings) by evaluating savings for all commitment levels 1..max."""
    raise NotImplementedError(
        "find_optimal_commitment: iterate over range(1, max(usage_hours)+1), "
        "call compute_savings for each C, return the C with the highest savings"
    )


def main():
    with open(PRICING_FILE) as f:
        pricing = json.load(f)

    od_rate = pricing["on_demand_per_hr"]
    ri_rate = pricing["ri_1yr_no_upfront_per_hr"]
    break_even = pricing["break_even_utilization_1yr"]

    usage = load_usage(USAGE_FILE)
    raise NotImplementedError(
        "Complete main():\n"
        "1. Call find_optimal_commitment(usage, od_rate, ri_rate)\n"
        "2. Compute annual_savings at the optimal level\n"
        "3. Write recommendation.json with the four required keys"
    )


if __name__ == "__main__":
    main()
PYEOF
fi

# ── checker.py (always refreshed) ────────────────────────────────────────────
cat > "$WORK/checker.py" << 'PYEOF'
#!/usr/bin/env python3
"""
checker.py — validates recommendation.json from recommend.py.

Reference:
  Optimal commitment: 8 instances
  Annual savings at C=8: $5,606.40
  Acceptable commitment range: [6, 10]  (±2)
  Acceptable savings range: [4765.44, 6447.36]  (±15%)
"""
import json
import os
import sys

WORK = os.path.dirname(os.path.abspath(__file__))
OUTPUT_FILE = os.path.join(WORK, "recommendation.json")

OPTIMAL_C = 8
OPTIMAL_SAVINGS = 5606.40
SAVINGS_TOL = 0.15
C_TOLERANCE = 2

def fail(msg):
    print(f"  FAIL  {msg}")
    return False

def ok(msg):
    print(f"  ok    {msg}")
    return True

try:
    with open(OUTPUT_FILE) as f:
        rec = json.load(f)
except FileNotFoundError:
    print("recommendation.json not found — run recommend.py first.")
    sys.exit(1)
except json.JSONDecodeError as e:
    print(f"recommendation.json is not valid JSON: {e}")
    sys.exit(1)

c     = rec.get("commitment_count")
ctype = rec.get("commitment_type")
sav   = rec.get("annual_savings_usd")
be    = rec.get("break_even_utilization")

results = []

if c is None:
    results.append(fail("commitment_count is missing"))
elif abs(int(c) - OPTIMAL_C) <= C_TOLERANCE:
    results.append(ok(f"commitment_count: {c}  (optimal is {OPTIMAL_C}, tolerance ±{C_TOLERANCE})"))
else:
    results.append(fail(f"commitment_count: {c}  (expected {OPTIMAL_C-C_TOLERANCE}–{OPTIMAL_C+C_TOLERANCE})"))

if sav is None:
    results.append(fail("annual_savings_usd is missing"))
else:
    lo = OPTIMAL_SAVINGS * (1 - SAVINGS_TOL)
    hi = OPTIMAL_SAVINGS * (1 + SAVINGS_TOL)
    if lo <= float(sav) <= hi:
        results.append(ok(f"annual_savings_usd: ${float(sav):,.2f}  (expected ${lo:,.2f}–${hi:,.2f})"))
    else:
        results.append(fail(f"annual_savings_usd: ${float(sav):,.2f}  (expected ${lo:,.2f}–${hi:,.2f})"))

if ctype is None:
    results.append(fail("commitment_type is missing"))
elif "1yr" in str(ctype) or "1_yr" in str(ctype) or "one_year" in str(ctype):
    results.append(ok(f"commitment_type: {ctype}"))
else:
    results.append(fail(f"commitment_type: {ctype}  (expected '1yr_no_upfront' or similar)"))

if be is None:
    results.append(fail("break_even_utilization is missing"))
elif 0.55 <= float(be) <= 0.65:
    results.append(ok(f"break_even_utilization: {be}  (expected ~0.60)"))
else:
    results.append(fail(f"break_even_utilization: {be}  (expected 0.55–0.65)"))

if all(results):
    print("\nAll checks passed. Run verify.sh to get the flag.")
    sys.exit(0)
else:
    print("\nSome checks failed. Re-read brief.md and check your formula.")
    sys.exit(1)
PYEOF

echo
echo "Work directory : $WORK"
echo "Files:"
echo "  usage_data.csv  — 8,760 hourly instance counts (365 days)"
echo "  pricing.json    — on-demand and RI rates"
echo "  recommend.py    — YOUR script (NotImplementedError stubs)"
echo "  checker.py      — local validation"
echo
echo "Quick start:"
echo "  cd $WORK"
echo "  python3 -c \"import csv; d=[int(r['instances']) for r in csv.DictReader(open('usage_data.csv'))]; print('avg:', sum(d)/len(d), 'min:', min(d), 'max:', max(d))\""
echo "  # Then implement recommend.py"
echo "  python3 recommend.py && python3 checker.py"
