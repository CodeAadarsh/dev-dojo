#!/usr/bin/env bash
# Plants scenario.json, starter answers.py, and checker.py for "Spot vs On-Demand Math".
# answers.py is preserved on re-run; scenario.json and checker.py are always refreshed.
set -euo pipefail

WORK="$HOME/.kube-dojo-work/course-47/03-spot-vs-ondemand-math"
mkdir -p "$WORK"

# ── scenario.json ─────────────────────────────────────────────────────────────
cat > "$WORK/scenario.json" << 'JSONEOF'
{
  "workload": {
    "name": "image-resize",
    "type": "stateless-queue-consumer",
    "instances": 20,
    "hours_per_month": 730,
    "spot_eligible": true,
    "interruption_handling": "job-returns-to-queue",
    "p99_job_duration_seconds": 90
  },
  "pricing": {
    "instance_type": "m5.xlarge",
    "on_demand_per_hr": 0.192,
    "spot_per_hr": 0.057,
    "region": "us-east-1",
    "note": "Pricing is illustrative; AWS spot prices fluctuate. Use these exact figures for the calculation."
  },
  "interruption_model": {
    "weekly_interruption_rate": 0.03,
    "interruption_cost_minutes": 2,
    "note": "3% of spot instances are interrupted per week. Each interruption costs 2 minutes of lost work. Jobs are re-queued automatically."
  }
}
JSONEOF

# ── starter answers.py (preserved on re-run) ─────────────────────────────────
if [ ! -f "$WORK/answers.py" ]; then
cat > "$WORK/answers.py" << 'PYEOF'
# answers.py — compute spot vs on-demand economics for image-resize.
# Read scenario.json for the numbers, then fill in the variables below.
# Run: python3 checker.py
# Then: bash courses/course-47-finops-cloud-cost/challenges/03-spot-vs-ondemand-math/verify.sh

# Monthly cost running 20 m5.xlarge instances on-demand for 730 hours
on_demand_monthly_cost = 0.0

# Monthly cost running 20 m5.xlarge spot instances for 730 hours
spot_monthly_cost = 0.0

# Savings percentage: (on_demand - spot) / on_demand * 100, rounded to 1 decimal
spot_savings_pct = 0.0

# Is spot appropriate for this specific workload? True or False
# (stateless, idempotent, queue-consumer, 90-second P99 job duration)
spot_is_appropriate = None
PYEOF
fi

# ── checker.py (always refreshed) ────────────────────────────────────────────
cat > "$WORK/checker.py" << 'PYEOF'
#!/usr/bin/env python3
"""
checker.py — validates spot-vs-ondemand answers.

Reference derivation:
  instances        = 20
  hours_per_month  = 730
  on_demand_rate   = $0.192/hr
  spot_rate        = $0.057/hr

  on_demand_monthly = 20 × 0.192 × 730 = $2,803.20
  spot_monthly      = 20 × 0.057 × 730 = $832.20
  savings_pct       = (2803.20 - 832.20) / 2803.20 × 100 = 70.3%
  spot_is_appropriate = True (stateless, idempotent, queue-consumer)
"""
import sys

CORRECT = {
    "on_demand_monthly_cost": 2803.20,
    "spot_monthly_cost": 832.20,
    "spot_savings_pct": 70.3,
    "spot_is_appropriate": True,
}
COST_TOLERANCE = 0.05   # ±5% for cost figures
PCT_TOLERANCE  = 2.0    # ±2 percentage points for savings %

try:
    import answers
except ImportError:
    print("answers.py not found in the current directory.")
    sys.exit(1)

MISSING = object()

def check_cost(label, got, expected, tol):
    if got is MISSING or got is None:
        print(f"  FAIL  {label}: not set")
        return False
    lo, hi = expected * (1 - tol), expected * (1 + tol)
    v = float(got)
    if lo <= v <= hi:
        print(f"  ok    {label}: ${v:.2f}  (expected ~${expected:.2f})")
        return True
    print(f"  FAIL  {label}: ${v:.2f}  (expected ${lo:.2f}–${hi:.2f})")
    return False

def check_pct(label, got, expected, tol):
    if got is MISSING or got is None:
        print(f"  FAIL  {label}: not set")
        return False
    v = float(got)
    if abs(v - expected) <= tol:
        print(f"  ok    {label}: {v:.1f}%  (expected {expected:.1f}% ±{tol}pp)")
        return True
    print(f"  FAIL  {label}: {v:.1f}%  (expected {expected - tol:.1f}%–{expected + tol:.1f}%)")
    return False

def check_bool(label, got, expected):
    if got is MISSING or got is None:
        print(f"  FAIL  {label}: not set")
        return False
    if got == expected:
        print(f"  ok    {label}: {got}")
        return True
    print(f"  FAIL  {label}: {got}  (expected {expected})")
    return False

results = [
    check_cost("on_demand_monthly_cost",
               getattr(answers, "on_demand_monthly_cost", MISSING),
               CORRECT["on_demand_monthly_cost"], COST_TOLERANCE),
    check_cost("spot_monthly_cost",
               getattr(answers, "spot_monthly_cost", MISSING),
               CORRECT["spot_monthly_cost"], COST_TOLERANCE),
    check_pct("spot_savings_pct",
              getattr(answers, "spot_savings_pct", MISSING),
              CORRECT["spot_savings_pct"], PCT_TOLERANCE),
    check_bool("spot_is_appropriate",
               getattr(answers, "spot_is_appropriate", MISSING),
               CORRECT["spot_is_appropriate"]),
]

if all(results):
    print("\nAll answers correct. Run verify.sh to get the flag.")
    sys.exit(0)
else:
    print("\nSome answers are off. Re-read scenario.json and check your arithmetic.")
    sys.exit(1)
PYEOF

echo
echo "Work directory : $WORK"
echo "Files:"
echo "  scenario.json  — workload profile and pricing data"
echo "  answers.py     — fill in the four variables"
echo "  checker.py     — validate locally before verify.sh"
echo
echo "Quick start:"
echo "  cd $WORK && python3 checker.py"
