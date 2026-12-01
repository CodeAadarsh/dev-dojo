#!/usr/bin/env bash
# Plants the "StateGraph Routing" starter into the work directory.
# Idempotent — overwrites stub and tests but does not delete .venv.
set -euo pipefail

WORK="$HOME/.kube-dojo-work/04-stategraph-routing"
mkdir -p "$WORK/tests"

# ── graph.py skeleton ─────────────────────────────────────────────────────────
cat > "$WORK/graph.py" << 'PYEOF'
# graph.py — a LangGraph StateGraph with conditional-edge routing
#
# The three node functions are provided. Implement route() and build_graph().
#
# The graph is a support triage flow:
#
#        START
#          │
#          ▼
#      [classify]  ── sets state["category"] = "billing" | "general"
#          │
#     route(state)            <-- YOU write this: returns "billing" or "general"
#        ╱       ╲
#       ▼         ▼
#   [billing]  [general]      <-- exactly ONE runs
#       │         │
#       ▼         ▼
#         END
#
# State is a TypedDict. Each node returns a PARTIAL dict that is merged into
# state. The "trail" field uses an `operator.add` reducer, so returning
# {"trail": ["classify"]} APPENDS rather than overwrites — that's how we prove
# which nodes actually ran.

import operator
from typing import Annotated, TypedDict

from langgraph.graph import StateGraph, START, END


class State(TypedDict):
    question: str
    category: str
    answer: str
    trail: Annotated[list, operator.add]   # reducer: append, don't overwrite


# ── provided nodes (do not modify) ────────────────────────────────────────────

def classify(state: State) -> dict:
    q = state["question"].lower()
    category = "billing" if any(k in q for k in ("refund", "charge", "invoice")) else "general"
    return {"category": category, "trail": ["classify"]}


def billing_node(state: State) -> dict:
    return {"answer": "Routing you to the billing team.", "trail": ["billing"]}


def general_node(state: State) -> dict:
    return {"answer": "Here is some general help.", "trail": ["general"]}


# ── implement these ───────────────────────────────────────────────────────────

def route(state: State) -> str:
    """Return the routing key for the conditional edge: "billing" or "general"
    (read it from the category that classify() set)."""
    raise NotImplementedError("Implement route()")


def build_graph():
    """
    Wire and compile the graph:
      - add nodes "classify", "billing", "general"
      - edge START -> "classify"
      - conditional edges from "classify" using route(), mapping
        {"billing": "billing", "general": "general"}
      - edge "billing" -> END and "general" -> END
    Return the compiled app (graph.compile()).
    """
    raise NotImplementedError("Implement build_graph()")
PYEOF

# ── tests/__init__.py ─────────────────────────────────────────────────────────
: > "$WORK/tests/__init__.py"

# ── tests/test_graph.py ───────────────────────────────────────────────────────
cat > "$WORK/tests/test_graph.py" << 'PYEOF'
import os
import sys
sys.path.insert(0, os.path.dirname(os.path.dirname(os.path.abspath(__file__))))

from graph import build_graph

INIT = {"question": "", "category": "", "answer": "", "trail": []}


def run(question):
    return build_graph().invoke({**INIT, "question": question})


def test_routes_to_billing():
    out = run("I want a refund for this charge")
    assert out["category"] == "billing", out
    assert out["answer"] == "Routing you to the billing team.", out
    assert out["trail"] == ["classify", "billing"], out


def test_routes_to_general():
    out = run("How do I reset my password?")
    assert out["category"] == "general", out
    assert out["answer"] == "Here is some general help.", out
    assert out["trail"] == ["classify", "general"], out


def test_only_one_branch_runs():
    out = run("refund please")
    assert "general" not in out["trail"], "general branch must not run for a billing query"
    out2 = run("just a question")
    assert "billing" not in out2["trail"], "billing branch must not run for a general query"
PYEOF

echo
echo "Work directory  : $WORK"
echo "Task            : implement route() and build_graph() in graph.py so all 3 tests pass."
echo
echo "Prerequisites   :"
echo "  cd $WORK"
echo "  python3 -m venv .venv && . .venv/bin/activate"
echo "  pip install langchain-core langgraph pytest"
echo
echo "Run tests       : cd $WORK && .venv/bin/pytest tests/ -v"
echo "Verify + flag   : bash courses/course-51-langchain-langgraph/challenges/04-stategraph-routing/verify.sh"
