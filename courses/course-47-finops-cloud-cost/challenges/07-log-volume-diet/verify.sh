#!/usr/bin/env bash
# Verifier for "Log Volume Diet".
set -uo pipefail

WORK="$HOME/.kube-dojo-work/course-47/07-log-volume-diet"
FLAG='KUBE{filter_early_sample_smart_keep_errors}'

fail() { echo "FAIL: $1"; exit 1; }

command -v python3 >/dev/null 2>&1 || fail "python3 not found in PATH"
[ -d "$WORK" ]             || fail "work directory missing — run setup.sh first"
[ -f "$WORK/logs.txt" ]    || fail "logs.txt missing — run setup.sh first"
[ -f "$WORK/filter.py" ]   || fail "filter.py not found — run setup.sh first"
[ -f "$WORK/checker.py" ]  || fail "checker.py not found — run setup.sh first"

echo "Running filter.py..."
cd "$WORK"
python3 filter.py || fail "filter.py exited with error — fix the script first"

[ -f "$WORK/filtered_logs.txt" ] || fail "filter.py did not produce filtered_logs.txt"

echo "Validating filtered_logs.txt..."
python3 checker.py || fail "checker found issues — see output above"

echo
echo "Log filter verified. Submit this flag in the platform:"
echo
echo "    $FLAG"
