#!/usr/bin/env bash
set -uo pipefail

FLAG='KUBE{semantic_chunking_with_overlap}'

WORK="$HOME/.kube-dojo-work/vector-databases/05-rag-chunking-strategy"

fail() { echo "FAIL: $1" >&2; exit 1; }

[ -d "$WORK" ] || fail "Work directory missing — run setup.sh first"
[ -f "$WORK/chunker.py" ]       || fail "chunker.py not found"
[ -f "$WORK/verify_chunks.py" ] || fail "verify_chunks.py not found"
[ -f "$WORK/document.txt" ]     || fail "document.txt not found — run setup.sh to regenerate"
[ -f "$WORK/chunks.json" ]      || fail "chunks.json not found — run python3 $WORK/chunker.py first"

python3 --version >/dev/null 2>&1 || fail "python3 not found"

cd "$WORK"
python3 -I verify_chunks.py
STATUS=$?

[ "$STATUS" -eq 0 ] || fail "chunks.json does not meet quality criteria — check chunker.py implementation"

echo ""
echo "Congratulations — semantic chunking produces valid chunks."
echo "Submit this flag in the platform:"
echo ""
echo "    $FLAG"
