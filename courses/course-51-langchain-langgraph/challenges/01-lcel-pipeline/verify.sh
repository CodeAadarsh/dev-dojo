#!/usr/bin/env bash
# Verifier for "LCEL Pipeline".
# Runs the pytest harness in the work directory; prints the flag only when
# all tests pass.  Exit 0 = solved, 1 = not yet.
set -uo pipefail

WORK="$HOME/.kube-dojo-work/01-lcel-pipeline"
FLAG='KUBE{lcel_is_just_runnables_piped}'

fail() { echo "✗ $1"; exit 1; }

[ -d "$WORK" ]                         || fail "work directory missing — run setup.sh first"
[ -f "$WORK/pipeline.py" ]             || fail "pipeline.py not found — run setup.sh first"
[ -f "$WORK/tests/test_pipeline.py" ]  || fail "tests/test_pipeline.py missing — run setup.sh first"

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
    fail "test suite has failures — fix pipeline.py and retry"
fi
