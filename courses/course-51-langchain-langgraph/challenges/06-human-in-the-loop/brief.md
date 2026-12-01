# Pause for Approval with interrupt()

Some actions an agent should never take on its own: wiring money, deleting a production table, emailing a customer, approving a large refund. The right pattern isn't "hope the prompt holds" — it's a hard **gate**: the graph runs up to the risky step, *pauses*, surfaces the decision to a human, and only continues once a person approves. Because the pause is backed by a checkpointer, the agent can wait minutes or days, survive a restart, and resume exactly where it stopped.

This is LangGraph's **human-in-the-loop** mechanism, and `interrupt()` is the whole trick. You'll build an expense-approval graph that parks before deciding and resumes on a human's verdict.

## Context

`setup.sh` plants:

```
~/.kube-dojo-work/06-human-in-the-loop/
├── approval.py            # State + `request` node provided; implement review() and build_app()
└── tests/
    └── test_approval.py   # 3 tests, using MemorySaver + Command
```

## Prerequisites

```bash
cd ~/.kube-dojo-work/06-human-in-the-loop
python3 -m venv .venv && . .venv/bin/activate
pip install langchain-core langgraph pytest
```

## Mission

### 1. `review(state)` — the gate

```python
decision = interrupt({"question": "Approve expense?", "amount": state["amount"]})
status = "approved" if decision == "approve" else "rejected"
return {"status": status, "trail": ["review"]}
```

`interrupt(payload)` pauses the graph and hands `payload` to the caller. On
**resume**, the same call *returns* the value the caller supplied, and the rest
of `review` runs.

### 2. `build_app(checkpointer)`

Wire `START → request → review → END` and compile **with** the checkpointer —
`interrupt()` cannot work without one.

## How the caller drives it

```python
app.invoke({"amount": 500, ...}, config={"configurable": {"thread_id": "t1"}})
# -> returns a dict containing "__interrupt__"; graph is paused before deciding

app.invoke(Command(resume="approve"), config={"configurable": {"thread_id": "t1"}})
# -> interrupt() returns "approve"; review finishes; status == "approved"
```

## The exact conditions `verify.sh` checks

| Test | What it asserts |
|------|-----------------|
| `test_first_invoke_interrupts` | first invoke returns an `"__interrupt__"` whose payload carries `amount`; `get_state().next == ("review",)` and status still `"pending"` |
| `test_resume_approve` | `Command(resume="approve")` → `status == "approved"`, `trail == ["request", "review"]`, no interrupt |
| `test_resume_reject` | `Command(resume="deny")` → `status == "rejected"` |

## Why `interrupt()` needs a checkpointer

A pause is only durable if the graph's state is *saved* at the pause point.
`interrupt()` writes a checkpoint keyed by the `thread_id`, returns control to
the caller, and waits. `Command(resume=value)` re-invokes that thread: LangGraph
reloads the checkpoint, re-enters the interrupted node, and `interrupt()` returns
`value` so execution continues. Compile without a checkpointer and `interrupt()`
raises — there's nowhere to save the pause. This is the same persistence you
built in challenge 5, now doing something only persistence can do.

One consequence worth internalizing: on resume, the interrupted node **re-runs
from its start**. Any work before the `interrupt()` call happens twice, so keep
pre-interrupt side effects idempotent (or put them after the gate).

## Verify

```bash
bash courses/course-51-langchain-langgraph/challenges/06-human-in-the-loop/verify.sh
```

All three tests green → flag printed.
