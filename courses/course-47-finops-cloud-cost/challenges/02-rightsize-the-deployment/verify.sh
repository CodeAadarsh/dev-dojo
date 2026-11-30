#!/usr/bin/env bash
# Verifier for "Rightsize the Deployment".
# Runs rightsize.py against metrics.csv, then validates recommendation.json.
# Prints the flag only when all checks pass.
set -uo pipefail

WORK="$HOME/.kube-dojo-work/course-47/02-rightsize-the-deployment"
FLAG='KUBE{p99_plus_headroom_not_peak}'

fail() { echo "FAIL: $1"; exit 1; }

command -v python3 >/dev/null 2>&1 || fail "python3 not found in PATH"
[ -d "$WORK" ]                 || fail "work directory missing — run setup.sh first"
[ -f "$WORK/metrics.csv" ]     || fail "metrics.csv missing — run setup.sh first"
[ -f "$WORK/rightsize.py" ]    || fail "rightsize.py not found in $WORK — run setup.sh first"
[ -f "$WORK/checker.py" ]      || fail "checker.py missing — run setup.sh first"

echo "Running rightsize.py..."
cd "$WORK"
python3 rightsize.py || fail "rightsize.py exited with error — fix the script first"

[ -f "$WORK/recommendation.json" ] || fail "rightsize.py did not produce recommendation.json"

echo "Validating recommendation.json..."
python3 checker.py || fail "checker.py found issues — see output above"

echo
echo "Rightsizing recommendation verified. Submit this flag in the platform:"
echo
echo "    $FLAG"
