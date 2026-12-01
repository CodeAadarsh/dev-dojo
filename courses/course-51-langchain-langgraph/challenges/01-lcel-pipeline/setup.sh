#!/usr/bin/env bash
# Plants the "LCEL Pipeline" starter into the work directory.
# Idempotent — re-running overwrites the stub and tests but does not delete .venv.
set -euo pipefail

WORK="$HOME/.kube-dojo-work/01-lcel-pipeline"
mkdir -p "$WORK/tests"

# ── pipeline.py skeleton ──────────────────────────────────────────────────────
cat > "$WORK/pipeline.py" << 'PYEOF'
# pipeline.py — compose LangChain Runnables with LCEL (the `|` pipe)
#
# Implement build_pipeline() and build_fanout() using ONLY the LangChain
# Expression Language. No API key, no network — the model is a deterministic
# FakeListChatModel injected by the tests.
#
# Key idea: in LangChain, *everything is a Runnable* — prompts, chat models,
# output parsers, and plain functions wrapped in RunnableLambda. The `|`
# operator wires them left-to-right into a RunnableSequence whose .invoke(),
# .batch(), and .stream() you get for free.

from langchain_core.prompts import PromptTemplate
from langchain_core.output_parsers import StrOutputParser
from langchain_core.runnables import (
    Runnable,
    RunnableLambda,
    RunnableParallel,
    RunnablePassthrough,
)


def build_pipeline(model: Runnable) -> Runnable:
    """
    Build and return an LCEL chain that:
      1. formats the prompt "Summarize the following text:\n\n{text}"
      2. runs the chat `model`
      3. parses the chat message to a plain string (StrOutputParser)
      4. normalizes the string: .strip() then .upper()

    The returned object must be a Runnable. Do NOT call .invoke() here —
    just build and return the composed chain.

    Called as: build_pipeline(model).invoke({"text": "..."}) -> str
    """
    raise NotImplementedError("Implement build_pipeline()")


def build_fanout(model: Runnable) -> Runnable:
    """
    Build an LCEL chain that fans the SAME input out to three branches in
    parallel and returns a dict with keys:
      - "summary":  the full build_pipeline(model) result (str)
      - "length":   the integer length of that summary
      - "original": the untouched input dict (use RunnablePassthrough)

    Use RunnableParallel (or the equivalent dict literal) so the branches
    share one input. Reuse build_pipeline(model) for the summary branch.

    Called as: build_fanout(model).invoke({"text": "..."}) -> dict
    """
    raise NotImplementedError("Implement build_fanout()")
PYEOF

# ── tests/__init__.py ─────────────────────────────────────────────────────────
: > "$WORK/tests/__init__.py"

# ── tests/test_pipeline.py ────────────────────────────────────────────────────
cat > "$WORK/tests/test_pipeline.py" << 'PYEOF'
import os
import sys
sys.path.insert(0, os.path.dirname(os.path.dirname(os.path.abspath(__file__))))

from langchain_core.runnables import Runnable
from langchain_core.language_models.fake_chat_models import FakeListChatModel

from pipeline import build_pipeline, build_fanout


def test_returns_runnable():
    m = FakeListChatModel(responses=["x"])
    assert isinstance(build_pipeline(m), Runnable)
    assert isinstance(build_fanout(m), Runnable)


def test_invoke_normalizes():
    m = FakeListChatModel(responses=["  a short summary  "])
    out = build_pipeline(m).invoke({"text": "hello world"})
    assert out == "A SHORT SUMMARY", f"got {out!r}"


def test_batch_preserves_order():
    # max_concurrency=1 forces sequential execution so the fake model's
    # scripted responses map 1:1 to inputs — deterministic, never flaky.
    m = FakeListChatModel(responses=["one", "two"])
    outs = build_pipeline(m).batch(
        [{"text": "x"}, {"text": "y"}], config={"max_concurrency": 1}
    )
    assert outs == ["ONE", "TWO"], f"got {outs!r}"


def test_fanout_shape():
    m = FakeListChatModel(responses=["hello"])
    out = build_fanout(m).invoke({"text": "greet"})
    assert out["summary"] == "HELLO", f"summary: {out!r}"
    assert out["length"] == 5, f"length: {out!r}"
    assert out["original"] == {"text": "greet"}, f"original: {out!r}"
PYEOF

echo
echo "Work directory  : $WORK"
echo "Task            : implement build_pipeline() and build_fanout() in pipeline.py"
echo "                  so all 4 tests pass."
echo
echo "Prerequisites   :"
echo "  cd $WORK"
echo "  python3 -m venv .venv && . .venv/bin/activate"
echo "  pip install langchain-core langgraph pytest"
echo
echo "Run tests       : cd $WORK && .venv/bin/pytest tests/ -v"
echo "Verify + flag   : bash courses/course-51-langchain-langgraph/challenges/01-lcel-pipeline/verify.sh"
