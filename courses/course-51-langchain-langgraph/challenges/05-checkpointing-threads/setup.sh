#!/usr/bin/env bash
# Plants the "Checkpointing & Threads" starter into the work directory.
# Idempotent — overwrites stub and tests but does not delete .venv.
set -euo pipefail

WORK="$HOME/.kube-dojo-work/05-checkpointing-threads"
mkdir -p "$WORK/tests"

# ── app.py skeleton ───────────────────────────────────────────────────────────
cat > "$WORK/app.py" << 'PYEOF'
# app.py — persistent, resumable LangGraph state with a checkpointer + threads
#
# The State and the single node are provided. Implement build_app() and bump().
#
# A checkpointer snapshots graph state after every super-step and stores it
# keyed by a thread_id. Re-invoking the SAME thread_id resumes from the last
# snapshot; a DIFFERENT thread_id starts fresh. That is what turns a one-shot
# graph into a durable, multi-turn conversation.
#
# State uses reducers:
#   count   : Annotated[int, operator.add]  -> each invoke's {"count": 1} ADDS
#   history : Annotated[list, operator.add] -> the node appends the running total
#
# So three bumps on one thread give count 1 -> 2 -> 3 and history [1, 2, 3],
# while a bump on a new thread gives count 1 and history [1].

import operator
from typing import Annotated, TypedDict

from langgraph.graph import StateGraph, START, END


class State(TypedDict):
    count: Annotated[int, operator.add]
    history: Annotated[list, operator.add]


# ── provided node (do not modify) ─────────────────────────────────────────────

def step(state: State) -> dict:
    """Record the current running count into history."""
    return {"history": [state["count"]]}


# ── implement these ───────────────────────────────────────────────────────────

def build_app(checkpointer):
    """
    Build the graph (node "step", START -> step -> END) and compile it WITH the
    given checkpointer so state persists across invocations. Return the compiled
    app.
    """
    raise NotImplementedError("Implement build_app()")


def bump(app, thread_id: str) -> dict:
    """
    Invoke `app` once for the given thread_id, adding 1 to the persisted count.

    - input must be {"count": 1, "history": []}
    - config must be {"configurable": {"thread_id": thread_id}}

    Return the resulting state dict (which includes the accumulated "count" and
    "history" for THIS thread).
    """
    raise NotImplementedError("Implement bump()")
PYEOF

# ── tests/__init__.py ─────────────────────────────────────────────────────────
: > "$WORK/tests/__init__.py"

# ── tests/test_app.py ─────────────────────────────────────────────────────────
cat > "$WORK/tests/test_app.py" << 'PYEOF'
import os
import sys
sys.path.insert(0, os.path.dirname(os.path.dirname(os.path.abspath(__file__))))

from langgraph.checkpoint.memory import MemorySaver

from app import build_app, bump


def test_state_persists_on_same_thread():
    app = build_app(MemorySaver())
    r1 = bump(app, "alice")
    r2 = bump(app, "alice")
    r3 = bump(app, "alice")
    assert [r1["count"], r2["count"], r3["count"]] == [1, 2, 3], (r1, r2, r3)
    assert r3["history"] == [1, 2, 3], r3["history"]


def test_threads_are_isolated():
    app = build_app(MemorySaver())
    bump(app, "alice")
    bump(app, "alice")
    rb = bump(app, "bob")
    assert rb["count"] == 1, f"bob must start fresh, got {rb!r}"
    assert rb["history"] == [1], rb["history"]


def test_get_state_reflects_checkpoint():
    app = build_app(MemorySaver())
    bump(app, "alice")
    bump(app, "alice")
    snap = app.get_state({"configurable": {"thread_id": "alice"}})
    assert snap.values["count"] == 2, snap.values
PYEOF

echo
echo "Work directory  : $WORK"
echo "Task            : implement build_app() and bump() in app.py so all 3 tests pass."
echo
echo "Prerequisites   :"
echo "  cd $WORK"
echo "  python3 -m venv .venv && . .venv/bin/activate"
echo "  pip install langchain-core langgraph pytest"
echo
echo "Run tests       : cd $WORK && .venv/bin/pytest tests/ -v"
echo "Verify + flag   : bash courses/course-51-langchain-langgraph/challenges/05-checkpointing-threads/verify.sh"
