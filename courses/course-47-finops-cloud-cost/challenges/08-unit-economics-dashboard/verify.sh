#!/usr/bin/env bash
# Verifier for "Unit Economics Dashboard".
set -uo pipefail

WORK="$HOME/.kube-dojo-work/course-47/08-unit-economics-dashboard"
FLAG='KUBE{unit_cost_regression_needs_a_denominator}'

fail() { echo "FAIL: $1"; exit 1; }

command -v python3 >/dev/null 2>&1 || fail "python3 not found in PATH"
[ -d "$WORK" ]                    || fail "work directory missing — run setup.sh first"
[ -f "$WORK/cost_traffic.csv" ]   || fail "cost_traffic.csv missing — run setup.sh first"
[ -f "$WORK/analysis.py" ]        || fail "analysis.py not found — run setup.sh first"
[ -f "$WORK/checker.py" ]         || fail "checker.py not found — run setup.sh first"

echo "Running analysis.py..."
cd "$WORK"
python3 analysis.py || fail "analysis.py exited with error — fix the script first"

[ -f "$WORK/dashboard.json" ] || fail "analysis.py did not produce dashboard.json"

echo "Validating dashboard.json..."
python3 checker.py || fail "checker found issues — see output above"

echo
echo "Unit economics dashboard verified. Submit this flag in the platform:"
echo
echo "    $FLAG"
