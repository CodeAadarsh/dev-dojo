#!/usr/bin/env bash
# Verifier for "Cardinality Explosion".
set -uo pipefail

WORK="$HOME/.kube-dojo-work/course-47/06-cardinality-explosion"
FLAG='KUBE{cardinality_is_a_label_product}'

fail() { echo "FAIL: $1"; exit 1; }

command -v python3 >/dev/null 2>&1 || fail "python3 not found in PATH"
[ -d "$WORK" ]                       || fail "work directory missing — run setup.sh first"
[ -f "$WORK/metrics_defs.json" ]     || fail "metrics_defs.json missing — run setup.sh first"
[ -f "$WORK/analysis.py" ]           || fail "analysis.py not found — run setup.sh first"
[ -f "$WORK/checker.py" ]            || fail "checker.py not found — run setup.sh first"

echo "Running analysis.py..."
cd "$WORK"
python3 analysis.py || fail "analysis.py exited with error — fix the script first"

[ -f "$WORK/answers.json" ] || fail "analysis.py did not produce answers.json"

echo "Validating answers.json..."
python3 checker.py || fail "checker found issues — see output above"

echo
echo "Cardinality analysis verified. Submit this flag in the platform:"
echo
echo "    $FLAG"
