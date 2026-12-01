#!/usr/bin/env bash
# Plants the "Human-in-the-Loop" starter into the work directory.
# Idempotent — overwrites stub and tests but does not delete .venv.
set -euo pipefail

WORK="$HOME/.kube-dojo-work/06-human-in-the-loop"
mkdir -p "$WORK/tests"

# ── approval.py skeleton ──────────────────────────────────────────────────────
cat > "$WORK/approval.py" << 'PYEOF'
# approval.py — pause a LangGraph run for human approval with interrupt()
#
# The State and the `request` node are provided. Implement the `review` node
# and build_app().
#
# interrupt(payload) PAUSES the graph mid-node and surfaces `payload` to the
# caller. The first invoke returns a state dict containing an "__interrupt__"
# entry instead of a final answer. The caller inspects the payload (the
# approval request), then RESUMES by invoking the graph again with
# Command(resume=<value>) — execution re-enters the review node and interrupt()
# returns that <value>.
#
# This REQUIRES a checkpointer and a thread_id: the graph must have somewhere to
# save its place while it waits for the human.
#
# Flow:
#     START -> request -> review (interrupt!) -> END
#
# State reducers:
#   trail : Annotated[list, operator.add]  -> nodes append their name

import operator
from typing import Annotated, TypedDict

from langgraph.graph import StateGraph, START, END
from langgraph.types import interrupt, Command  # Command is re-exported for the caller


class State(TypedDict):
    amount: int
    status: str
    trail: Annotated[list, operator.add]


# ── provided node (do not modify) ─────────────────────────────────────────────

def request(state: State) -> dict:
    """Mark the expense as awaiting review."""
    return {"status": "pending", "trail": ["request"]}


# ── implement these ───────────────────────────────────────────────────────────

def review(state: State) -> dict:
    """
    Pause for a human decision, then record the outcome.

    1. Call interrupt({"question": "Approve expense?", "amount": state["amount"]})
       and capture its return value as `decision`.
    2. If decision == "approve": status = "approved", else status = "rejected".
    3. Return {"status": status, "trail": ["review"]}.

    On the FIRST run interrupt() pauses the graph; on resume (via
    Command(resume=...)) interrupt() returns the resume value and the rest of
    this function runs.
    """
    raise NotImplementedError("Implement review()")


def build_app(checkpointer):
    """
    Wire START -> request -> review -> END and compile WITH the checkpointer
    (interrupt() requires one). Return the compiled app.
    """
    raise NotImplementedError("Implement build_app()")
PYEOF

# ── tests/__init__.py ─────────────────────────────────────────────────────────
: > "$WORK/tests/__init__.py"

# ── tests/test_approval.py ────────────────────────────────────────────────────
cat > "$WORK/tests/test_approval.py" << 'PYEOF'
import os
import sys
sys.path.insert(0, os.path.dirname(os.path.dirname(os.path.abspath(__file__))))

from langgraph.checkpoint.memory import MemorySaver
from langgraph.types import Command

from approval import build_app


def cfg(thread_id):
    return {"configurable": {"thread_id": thread_id}}


def start(app, thread_id, amount):
    return app.invoke({"amount": amount, "status": "", "trail": []}, config=cfg(thread_id))


def test_first_invoke_interrupts():
    app = build_app(MemorySaver())
    out = start(app, "t1", 500)
    assert "__interrupt__" in out, "graph must pause with an __interrupt__"
    # payload carries the approval request
    payload = out["__interrupt__"][0].value
    assert payload["amount"] == 500, payload
    # graph is parked before review; status still pending
    snap = app.get_state(cfg("t1"))
    assert snap.values["status"] == "pending", snap.values
    assert snap.next == ("review",), snap.next


def test_resume_approve():
    app = build_app(MemorySaver())
    start(app, "t2", 500)
    final = app.invoke(Command(resume="approve"), config=cfg("t2"))
    assert "__interrupt__" not in final, "graph should have completed"
    assert final["status"] == "approved", final
    assert final["trail"] == ["request", "review"], final


def test_resume_reject():
    app = build_app(MemorySaver())
    start(app, "t3", 9000)
    final = app.invoke(Command(resume="deny"), config=cfg("t3"))
    assert final["status"] == "rejected", final
    assert final["trail"] == ["request", "review"], final
PYEOF

echo
echo "Work directory  : $WORK"
echo "Task            : implement review() and build_app() in approval.py so all 3 tests pass."
echo
echo "Prerequisites   :"
echo "  cd $WORK"
echo "  python3 -m venv .venv && . .venv/bin/activate"
echo "  pip install langchain-core langgraph pytest"
echo
echo "Run tests       : cd $WORK && .venv/bin/pytest tests/ -v"
echo "Verify + flag   : bash courses/course-51-langchain-langgraph/challenges/06-human-in-the-loop/verify.sh"
