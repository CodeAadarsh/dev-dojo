# Drive a Tool-Calling Agent Loop

An LLM can't add two large numbers reliably, hit your database, or call an API — but it *can* decide which tool to call and with what arguments. That's tool calling: the model emits a structured request (`add(a=2, b=3)`), your code runs it, and you feed the result back so the model can continue. Wrap that exchange in a loop and you have an agent.

The subtle part isn't defining tools — it's the **message protocol**. Each tool call the model makes must be answered with a `ToolMessage` carrying the matching `tool_call_id`, appended *after* the `AIMessage` that requested it. Get the order or the IDs wrong and real providers reject the conversation. And every loop needs a hard step budget, or one planner mistake becomes an infinite, billable loop.

## Context

`setup.sh` plants:

```
~/.kube-dojo-work/03-tool-calling-agent/
├── agent.py           # implement run_agent(); StepBudgetExceeded is provided
└── tests/
    └── test_agent.py  # provides @tool add/multiply + a ScriptedToolModel; 5 tests
```

The tests inject a **`ScriptedToolModel`** — a chat model that returns a fixed sequence of `AIMessage`s (some carrying `tool_calls`, the last a plain answer) and records the messages it was called with. A plain `FakeListChatModel` can't help here: it only returns text, never `tool_calls`. The scripted model lets us exercise the full loop deterministically and *prove* you fed tool results back.

## Prerequisites

```bash
cd ~/.kube-dojo-work/03-tool-calling-agent
python3 -m venv .venv && . .venv/bin/activate
pip install langchain-core langgraph pytest
```

## Mission

Implement `run_agent(model, tools, question, max_steps=5)`:

1. Seed `messages = [HumanMessage(content=question)]`.
2. Loop up to `max_steps` times:
   - `ai = model.invoke(messages)`; **append `ai` to `messages`**.
   - If `ai.tool_calls` is empty → return `ai.content` (final answer).
   - Otherwise, for each tool call (a dict with `"name"`, `"args"`, `"id"`):
     - raise `ValueError` if `name` not in `tools`,
     - `result = tools[name].invoke(args)`,
     - append `ToolMessage(content=str(result), tool_call_id=id)`.
3. If the loop exhausts `max_steps` with no answer → raise `StepBudgetExceeded`.

**Order matters:** append the `AIMessage` before its `ToolMessage`s.

## The exact conditions `verify.sh` checks

| Test | What it asserts |
|------|-----------------|
| `test_single_tool_then_answer` | one `add` call, result `5` fed back as a `ToolMessage` on the 2nd model call, answer returned |
| `test_two_tool_chain` | `add` → `multiply` → answer; all three steps run |
| `test_immediate_answer_no_tools` | a no-tool-call message returns immediately after one model call |
| `test_step_budget_enforced` | a model that always requests a tool raises `StepBudgetExceeded` at `max_steps=3` |
| `test_unknown_tool_raises` | a tool name not in `tools` raises `ValueError`/`KeyError` |

## Why the step budget is non-negotiable

Every model call in an agent loop costs money and latency. Without a ceiling, a planner that returns a `tool_call` when it meant to answer loops forever — the classic "$200 bill and an OOM kill" post-mortem. `for _ in range(max_steps)` with a `raise StepBudgetExceeded` on fall-through is the circuit breaker. Set the budget to a small multiple of your deepest legitimate tool chain; when it trips, surface the error — never silently return a partial answer.

This is exactly the loop `langgraph.prebuilt.create_react_agent` runs for you in production; building it by hand once is how you understand what that abstraction is doing.

## Verify

```bash
bash courses/course-51-langchain-langgraph/challenges/03-tool-calling-agent/verify.sh
```

All five tests green → flag printed.
