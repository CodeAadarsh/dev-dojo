#!/usr/bin/env bash
set -uo pipefail

FLAG='KUBE{embedding_lru_cache_sixty_percent}'

WORK="$HOME/.kube-dojo-work/vector-databases/06-embedding-cache-hit-rate"

fail() { echo "FAIL: $1" >&2; exit 1; }

[ -d "$WORK" ] || fail "Work directory missing — run setup.sh first"
[ -f "$WORK/embedding_cache.py" ] || fail "embedding_cache.py not found"
[ -f "$WORK/test_cache.py" ]      || fail "test_cache.py not found"
[ -f "$WORK/workload.json" ]      || fail "workload.json not found — run setup.sh to regenerate"

python3 --version >/dev/null 2>&1 || fail "python3 not found"

cd "$WORK"
python3 -I test_cache.py
STATUS=$?

[ "$STATUS" -eq 0 ] || fail "Hit rate is below 0.60 — check your EmbeddingCache implementation"

echo ""
echo "Congratulations — EmbeddingCache achieves >= 60% hit rate."
echo "Submit this flag in the platform:"
echo ""
echo "    $FLAG"
