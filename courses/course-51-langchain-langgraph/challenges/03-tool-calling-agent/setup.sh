#!/usr/bin/env bash
# Plants the "Tool-Calling Agent" starter into the work directory.
# Idempotent — overwrites stub and tests but does not delete .venv.
set -euo pipefail

WORK="$HOME/.kube-dojo-work/03-tool-calling-agent"
mkdir -p "$WORK/tests"

# ── agent.py skeleton ─────────────────────────────────────────────────────────
cat > "$WORK/agent.py" << 'PYEOF'
# agent.py — a tool-calling agent loop over LangChain messages
#
# Implement run_agent() only. StepBudgetExceeded is provided.
#
# A tool-calling agent is a loop over chat messages:
#
#   1. Call model.invoke(messages) -> an AIMessage.
#   2. If the AIMessage has NO .tool_calls, it is the final answer:
#      return ai.content.
#   3. Otherwise, for each tool call in ai.tool_calls (each a dict with
#      "name", "args", "id"):
#        - look up tools[name]  (raise ValueError if the name is unknown)
#        - call tool.invoke(args)
#        - append a ToolMessage(content=str(result), tool_call_id=id)
#      ...then loop so the model sees the results and decides the next step.
#   4. Never loop forever: after max_steps model calls with no final answer,
#      raise StepBudgetExceeded.
#
# IMPORTANT ordering: append the AIMessage to `messages` BEFORE the matching
# ToolMessages — a ToolMessage with no preceding tool-call AIMessage is an
# invalid conversation and real providers reject it.

from typing import Any, Dict, List

from langchain_core.messages import HumanMessage, ToolMessage, BaseMessage
from langchain_core.language_models import BaseChatModel
from langchain_core.tools import BaseTool


class StepBudgetExceeded(RuntimeError):
    """Raised when run_agent exhausts max_steps without a final answer."""


def run_agent(
    model: BaseChatModel,
    tools: Dict[str, BaseTool],
    question: str,
    max_steps: int = 5,
) -> str:
    """
    Drive the model through the tool-call / answer cycle.

    Args:
        model:     a chat model that returns AIMessages (possibly with tool_calls)
        tools:     name -> tool mapping; dispatch tool_calls through this
        question:  the user's question (seeds the message list as a HumanMessage)
        max_steps: max model invocations before StepBudgetExceeded

    Returns:
        The content of the first AIMessage that has no tool_calls.

    Raises:
        StepBudgetExceeded: no final answer within max_steps
        ValueError:         the model named a tool not present in `tools`
    """
    raise NotImplementedError("Implement run_agent()")
PYEOF

# ── tests/__init__.py ─────────────────────────────────────────────────────────
: > "$WORK/tests/__init__.py"

# ── tests/test_agent.py ───────────────────────────────────────────────────────
cat > "$WORK/tests/test_agent.py" << 'PYEOF'
import os
import sys
from typing import List

sys.path.insert(0, os.path.dirname(os.path.dirname(os.path.abspath(__file__))))

import pytest
from langchain_core.tools import tool
from langchain_core.messages import AIMessage, ToolMessage, BaseMessage
from langchain_core.language_models.chat_models import BaseChatModel
from langchain_core.outputs import ChatResult, ChatGeneration

from agent import run_agent, StepBudgetExceeded


@tool
def add(a: int, b: int) -> int:
    """Add two integers."""
    return a + b


@tool
def multiply(a: int, b: int) -> int:
    """Multiply two integers."""
    return a * b


TOOLS = {"add": add, "multiply": multiply}


def tc(name, args, id):
    """Build a tool-call dict in the shape AIMessage.tool_calls uses."""
    return {"name": name, "args": args, "id": id, "type": "tool_call"}


class ScriptedToolModel(BaseChatModel):
    """Returns a pre-scripted AIMessage per invoke (ignoring input), and records
    the messages it was called with so tests can assert tool results were fed
    back. The last scripted message repeats if the loop runs longer."""

    script: List[AIMessage]
    calls: List[List[BaseMessage]] = []
    idx: int = 0

    @property
    def _llm_type(self) -> str:
        return "scripted-tool"

    def _generate(self, messages, stop=None, run_manager=None, **kwargs):
        self.calls.append(list(messages))
        msg = self.script[min(self.idx, len(self.script) - 1)]
        self.idx += 1
        return ChatResult(generations=[ChatGeneration(message=msg)])


def test_single_tool_then_answer():
    m = ScriptedToolModel(script=[
        AIMessage(content="", tool_calls=[tc("add", {"a": 2, "b": 3}, "1")]),
        AIMessage(content="The sum is 5."),
    ])
    out = run_agent(m, TOOLS, "add 2 and 3")
    assert out == "The sum is 5.", f"got {out!r}"
    assert len(m.calls) == 2, "model should be called twice (tool, then answer)"
    fed_back = [x for x in m.calls[1] if isinstance(x, ToolMessage)]
    assert any(t.content == "5" for t in fed_back), \
        "the tool result '5' must be fed back as a ToolMessage on the 2nd call"


def test_two_tool_chain():
    m = ScriptedToolModel(script=[
        AIMessage(content="", tool_calls=[tc("add", {"a": 2, "b": 3}, "1")]),
        AIMessage(content="", tool_calls=[tc("multiply", {"a": 5, "b": 4}, "2")]),
        AIMessage(content="Result: 20"),
    ])
    out = run_agent(m, TOOLS, "add then multiply")
    assert out == "Result: 20", f"got {out!r}"
    assert m.idx == 3, "all three scripted steps must run"


def test_immediate_answer_no_tools():
    m = ScriptedToolModel(script=[AIMessage(content="No tools needed.")])
    out = run_agent(m, TOOLS, "hello")
    assert out == "No tools needed.", f"got {out!r}"
    assert len(m.calls) == 1


def test_step_budget_enforced():
    m = ScriptedToolModel(script=[
        AIMessage(content="", tool_calls=[tc("add", {"a": 1, "b": 1}, "x")]),
    ])
    with pytest.raises(StepBudgetExceeded):
        run_agent(m, TOOLS, "infinite", max_steps=3)


def test_unknown_tool_raises():
    m = ScriptedToolModel(script=[
        AIMessage(content="", tool_calls=[tc("divide", {"a": 1, "b": 1}, "x")]),
    ])
    with pytest.raises((ValueError, KeyError)):
        run_agent(m, TOOLS, "divide", max_steps=2)
PYEOF

echo
echo "Work directory  : $WORK"
echo "Task            : implement run_agent() in agent.py so all 5 tests pass."
echo
echo "Prerequisites   :"
echo "  cd $WORK"
echo "  python3 -m venv .venv && . .venv/bin/activate"
echo "  pip install langchain-core langgraph pytest"
echo
echo "Run tests       : cd $WORK && .venv/bin/pytest tests/ -v"
echo "Verify + flag   : bash courses/course-51-langchain-langgraph/challenges/03-tool-calling-agent/verify.sh"
