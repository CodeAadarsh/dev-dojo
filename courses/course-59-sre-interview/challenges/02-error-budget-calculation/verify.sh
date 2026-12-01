#!/usr/bin/env bash
set -uo pipefail

WORK_DIR="$HOME/.kube-dojo-work/sre-interview/02-error-budget-calculation"
SCRIPT="$WORK_DIR/calculate_budget.py"
fail() { echo "FAIL: $1" >&2; exit 1; }
pass() { echo "    [PASS] $1"; }

echo "==> Verifying: Error Budget Calculation"

[ -d "$WORK_DIR" ] || fail "Work directory not found — run setup.sh first"
[ -f "$WORK_DIR/availability_log.csv" ] || fail "availability_log.csv not found — run setup.sh first"
[ -f "$SCRIPT" ] || fail "Script not found at $SCRIPT — write your Python script first"

pass "Script file exists"

OUTPUT=$(python3 -I "$SCRIPT" 2>&1) || fail "Script exited with non-zero status: $OUTPUT"

echo "$OUTPUT" | grep -q "Error budget remaining:" || \
  fail "Output does not contain 'Error budget remaining:' — check your print format"
pass "Output contains 'Error budget remaining:'"

echo "$OUTPUT" | grep -q "Error budget remaining: 28.8%" || \
  fail "Expected 'Error budget remaining: 28.8%' but got: $(echo "$OUTPUT" | grep 'Error budget remaining:')"
pass "Calculated value is correct: 28.8%"

echo ""
echo "==> Calculation correct. Budget math verified."
echo ""
printf '%s' 'KUBE{error_budget_remaining_28_8_percent}'
echo ""
