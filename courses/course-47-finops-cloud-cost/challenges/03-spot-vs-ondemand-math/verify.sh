#!/usr/bin/env bash
# Verifier for "Spot vs On-Demand Math".
set -uo pipefail

WORK="$HOME/.kube-dojo-work/course-47/03-spot-vs-ondemand-math"
FLAG='KUBE{spot_wins_on_fault_tolerant_workloads}'

fail() { echo "FAIL: $1"; exit 1; }

command -v python3 >/dev/null 2>&1 || fail "python3 not found in PATH"
[ -d "$WORK" ]             || fail "work directory missing — run setup.sh first"
[ -f "$WORK/answers.py" ]  || fail "answers.py not found — run setup.sh first"
[ -f "$WORK/checker.py" ]  || fail "checker.py not found — run setup.sh first"

cd "$WORK"
python3 checker.py || fail "checker found incorrect answers — see output above"

echo
echo "Spot economics verified. Submit this flag in the platform:"
echo
echo "    $FLAG"
