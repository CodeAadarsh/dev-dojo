#!/usr/bin/env bash
set -uo pipefail

FLAG='KUBE{hnsw_recall_at_ten_tuned}'

fail() { echo "FAIL: $1" >&2; exit 1; }

WORK="$HOME/.kube-dojo-work/vector-databases/01-hnsw-parameter-tuning"

[ -d "$WORK" ] || fail "Work directory missing — run setup.sh first"
[ -f "$WORK/params.json" ]    || fail "params.json not found in $WORK"
[ -f "$WORK/test_recall.py" ] || fail "test_recall.py not found in $WORK"
[ -f "$WORK/corpus.npy" ]     || fail "corpus.npy not found — run setup.sh to regenerate"

python3 --version >/dev/null 2>&1 || fail "python3 not found on PATH"
python3 -c "import hnswlib" 2>/dev/null || fail "hnswlib not installed — run: pip install hnswlib"
python3 -c "import numpy"   2>/dev/null || fail "numpy not installed — run: pip install numpy"

cd "$WORK"
python3 -I test_recall.py
STATUS=$?

[ "$STATUS" -eq 0 ] || fail "recall@10 is below 0.95 — keep tuning params.json"

echo ""
echo "Congratulations — HNSW index tuned to recall@10 >= 0.95."
echo "Submit this flag in the platform:"
echo ""
echo "    $FLAG"
