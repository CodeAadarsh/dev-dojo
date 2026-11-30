#!/usr/bin/env bash
set -uo pipefail

FLAG='KUBE{rrf_fusion_ndcg_above_threshold}'

WORK="$HOME/.kube-dojo-work/vector-databases/04-hybrid-search-rrf"

fail() { echo "FAIL: $1" >&2; exit 1; }

[ -d "$WORK" ] || fail "Work directory missing — run setup.sh first"
[ -f "$WORK/rrf_search.py" ]  || fail "rrf_search.py not found"
[ -f "$WORK/test_ndcg.py" ]   || fail "test_ndcg.py not found"
[ -f "$WORK/bm25_index.pkl" ] || fail "bm25_index.pkl not found — run setup.sh to regenerate"
[ -f "$WORK/hnsw_index.bin" ] || fail "hnsw_index.bin not found — run setup.sh to regenerate"

python3 --version >/dev/null 2>&1 || fail "python3 not found"
python3 -c "import hnswlib"    2>/dev/null || fail "hnswlib not installed: pip install hnswlib"
python3 -c "import rank_bm25" 2>/dev/null || fail "rank_bm25 not installed: pip install rank-bm25"

cd "$WORK"
python3 -I test_ndcg.py
STATUS=$?

[ "$STATUS" -eq 0 ] || fail "NDCG@10 is below 0.80 — check your rrf_fusion() implementation"

echo ""
echo "Congratulations — hybrid RRF search achieves NDCG@10 >= 0.80."
echo "Submit this flag in the platform:"
echo ""
echo "    $FLAG"
