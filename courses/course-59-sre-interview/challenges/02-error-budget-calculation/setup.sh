#!/usr/bin/env bash
set -euo pipefail

WORK_DIR="$HOME/.kube-dojo-work/sre-interview/02-error-budget-calculation"

echo "==> Setting up: Error Budget Calculation"

mkdir -p "$WORK_DIR"

# Generate the availability log CSV
# 30 days, 100k requests/day
# Distribution: 24 days × 70 failures + 6 days × 76 failures = 2136 total failures
# Budget for 99.9% SLO = 0.001 × 3,000,000 = 3,000
# consumed = 2136 / 3000 = 71.2%
# remaining = 28.8%

cat > "$WORK_DIR/availability_log.csv" << 'CSVEOF'
date,total_requests,successful_requests
2026-11-01,100000,99930
2026-11-02,100000,99930
2026-11-03,100000,99924
2026-11-04,100000,99930
2026-11-05,100000,99930
2026-11-06,100000,99924
2026-11-07,100000,99930
2026-11-08,100000,99930
2026-11-09,100000,99930
2026-11-10,100000,99924
2026-11-11,100000,99930
2026-11-12,100000,99930
2026-11-13,100000,99930
2026-11-14,100000,99924
2026-11-15,100000,99930
2026-11-16,100000,99930
2026-11-17,100000,99930
2026-11-18,100000,99924
2026-11-19,100000,99930
2026-11-20,100000,99930
2026-11-21,100000,99924
2026-11-22,100000,99930
2026-11-23,100000,99930
2026-11-24,100000,99930
2026-11-25,100000,99930
2026-11-26,100000,99930
2026-11-27,100000,99930
2026-11-28,100000,99930
2026-11-29,100000,99930
2026-11-30,100000,99930
CSVEOF

echo ""
echo "==> Setup complete."
echo "    Work directory: $WORK_DIR"
echo "    Log file: $WORK_DIR/availability_log.csv"
echo ""
echo "    SLO: 99.9% request success rate over 30 days"
echo ""
echo "    Write your script at: $WORK_DIR/calculate_budget.py"
echo "    Required output format: 'Error budget remaining: 28.8%'"
echo "    Then run: bash verify.sh"
