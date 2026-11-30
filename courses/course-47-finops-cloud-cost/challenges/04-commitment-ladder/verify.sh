#!/usr/bin/env bash
# Verifier for "Commitment Ladder".
set -uo pipefail

WORK="$HOME/.kube-dojo-work/course-47/04-commitment-ladder"
FLAG='KUBE{commit_to_what_you_consistently_use}'

fail() { echo "FAIL: $1"; exit 1; }

command -v python3 >/dev/null 2>&1 || fail "python3 not found in PATH"
[ -d "$WORK" ]                 || fail "work directory missing — run setup.sh first"
[ -f "$WORK/usage_data.csv" ]  || fail "usage_data.csv missing — run setup.sh first"
[ -f "$WORK/recommend.py" ]    || fail "recommend.py not found — run setup.sh first"
[ -f "$WORK/checker.py" ]      || fail "checker.py not found — run setup.sh first"

echo "Running recommend.py..."
cd "$WORK"
python3 recommend.py || fail "recommend.py exited with error — fix the script first"

[ -f "$WORK/recommendation.json" ] || fail "recommend.py did not produce recommendation.json"

echo "Validating recommendation.json..."
python3 checker.py || fail "checker found issues — see output above"

echo
echo "Commitment analysis verified. Submit this flag in the platform:"
echo
echo "    $FLAG"
