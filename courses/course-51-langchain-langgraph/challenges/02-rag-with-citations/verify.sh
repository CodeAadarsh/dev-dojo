#!/usr/bin/env bash
# Verifier for "RAG with Citations".
set -uo pipefail

WORK="$HOME/.kube-dojo-work/02-rag-with-citations"
FLAG='KUBE{rag_grounds_answers_in_retrieved_context}'

fail() { echo "✗ $1"; exit 1; }

[ -d "$WORK" ]                    || fail "work directory missing — run setup.sh first"
[ -f "$WORK/rag.py" ]             || fail "rag.py not found — run setup.sh first"
[ -f "$WORK/tests/test_rag.py" ]  || fail "tests/test_rag.py missing — run setup.sh first"

cd "$WORK"

if [ -f ".venv/bin/pytest" ]; then
    PYTEST=".venv/bin/pytest"
elif command -v pytest >/dev/null 2>&1; then
    PYTEST="pytest"
else
    fail "pytest not found — create the venv: cd $WORK && python3 -m venv .venv && . .venv/bin/activate && pip install langchain-core langgraph pytest"
fi

if $PYTEST tests/ -q 2>&1; then
    echo
    echo "All tests passed. Submit this flag in the platform:"
    echo
    echo "    $FLAG"
else
    fail "test suite has failures — fix rag.py and retry"
fi
