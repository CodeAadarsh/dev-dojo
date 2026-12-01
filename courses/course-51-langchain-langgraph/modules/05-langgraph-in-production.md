# LangGraph in Production: Persistence & Human-in-the-Loop

> **Module 05 · Course 51** — A graph that forgets everything the moment `invoke` returns is a toy. Production agents run for minutes or hours, survive process restarts, pause to ask a human for approval, and resume exactly where they left off. The feature that unlocks all of this is one argument to `compile`: a checkpointer. This module turns your stateless `StateGraph` into a durable, resumable, interruptible system.

You already built a `StateGraph` with typed state, reducers, and conditional edges in module 4. That graph ran start-to-finish in a single call and threw its state away. Here we make state *persist* — and once state persists, pausing and resuming become almost free.

---

## Why Persistence Changes Everything

A plain compiled graph is a pure function: `state_in → state_out`. Useful, but it means:

- A crash mid-run loses all progress — you restart from scratch.
- There is no "conversation" — turn 2 has no memory of turn 1.
- You cannot pause to ask a human a question and come back later.
- You cannot inspect *why* the agent did what it did after the fact.

A **checkpointer** fixes all four. It writes a snapshot of the full graph state after every super-step. That snapshot is keyed by a **thread**, so re-invoking the same thread continues from the last snapshot instead of starting over.

```
Stateless graph:                 Persisted graph:
  invoke → run → discard           invoke → run → checkpoint ─┐
                                   invoke → resume ◄──────────┘
```

---

## Checkpointers & Checkpoints

A **checkpoint** is a snapshot of the entire graph state *after a super-step* — the values of every channel, plus metadata (which nodes run next, the parent checkpoint, the step number). A **super-step** is one "tick" of the graph: every node scheduled in that tick reads state, returns updates, and the reducers merge those updates into the channels. Then the checkpoint is written.

```
invoke(input, config)
      │
      ▼
 ┌───────────── super-step 0 ─────────────┐
 │ scheduled nodes read state → updates    │
 │ reducers merge updates into channels    │
 └──────────────────┬──────────────────────┘
                    ▼
            [ checkpoint written ]   ← full state snapshot + metadata
                    │
      ┌───────────── super-step 1 ─────────────┐
      │ next nodes run …                        │
      └──────────────────┬──────────────────────┘
                         ▼
                 [ checkpoint written ]
```

You enable persistence by passing a checkpointer to `compile`:

```python
from langgraph.checkpoint.memory import MemorySaver

saver = MemorySaver()
app = builder.compile(checkpointer=saver)
```

`MemorySaver` keeps checkpoints in a Python dict — perfect for tests and local dev, gone when the process dies. For real durability you swap in a backend saver; the graph code is identical, only the saver changes:

| Saver | Backing store | Use for |
|-------|---------------|---------|
| `MemorySaver` | in-process dict | tests, notebooks, this course's challenges |
| `SqliteSaver` (`langgraph-checkpoint-sqlite`) | a SQLite file | single-node apps, desktop tools |
| `PostgresSaver` (`langgraph-checkpoint-postgres`) | Postgres | multi-replica production services |

The backend savers live in separate packages and expose `.from_conn_string(...)` context managers, but the `compile(checkpointer=...)` call and everything below are unchanged. Pick the saver for your deployment; write the graph once.

---

## Threads: Independent, Resumable State

A checkpointer can hold many conversations at once. Each is a **thread**, identified by a `thread_id` you pass in the config:

```python
config = {"configurable": {"thread_id": "user-42"}}
```

Every thread has its own independent timeline of checkpoints. Re-invoking the same `thread_id` continues from that thread's last checkpoint. A different `thread_id` is fully isolated — it starts fresh.

```
MemorySaver (one checkpointer, many threads)
   ├── thread_id="A" ─► [ckpt0]→[ckpt1]→[ckpt2]   (its own growing timeline)
   └── thread_id="B" ─► [ckpt0]                    (isolated, starts fresh)
```

### Complete example: an accumulator across invocations

This is the whole point of threads — state survives between calls. Note the reducer: `operator.add` on a list means each node update is *appended*, not overwritten, so the list grows across invokes on the same thread.

```python
import operator
from typing import Annotated, TypedDict
from langgraph.graph import StateGraph, START, END
from langgraph.checkpoint.memory import MemorySaver


class State(TypedDict):
    # operator.add on a list => updates are appended, not replaced
    events: Annotated[list[str], operator.add]


def record(state: State) -> dict:
    n = len(state["events"])
    return {"events": [f"step-{n}"]}


builder = StateGraph(State)
builder.add_node("record", record)
builder.add_edge(START, "record")
builder.add_edge("record", END)

app = builder.compile(checkpointer=MemorySaver())

# Thread A: state persists and GROWS across three separate invokes.
cfg_a = {"configurable": {"thread_id": "A"}}
print(app.invoke({"events": []}, cfg_a)["events"])   # ['step-0']
print(app.invoke({"events": []}, cfg_a)["events"])   # ['step-0', 'step-1']
print(app.invoke({"events": []}, cfg_a)["events"])   # ['step-0', 'step-1', 'step-2']

# Thread B: a different thread_id is ISOLATED — it starts from nothing.
cfg_b = {"configurable": {"thread_id": "B"}}
print(app.invoke({"events": []}, cfg_b)["events"])   # ['step-0']
```

On the second invoke of thread A, the reducer appends the input `[]` (no change) to the checkpointed `['step-0']`, then `record` sees `len == 1` and appends `'step-1'`. Thread B never saw any of that. One checkpointer, two completely separate state machines, distinguished only by `thread_id`.

> If you had used the default "last value wins" channel instead of `operator.add`, passing `{"events": []}` on each invoke would *overwrite* the list back to empty. The reducer is what makes accumulation work — this is the same reducer discipline from module 4, now observed across process-level invocations.

---

## Inspecting State: `get_state` and Time Travel

Because checkpoints are durable, you can read a thread's state without running the graph:

```python
snap = app.get_state(cfg_a)      # a StateSnapshot
snap.values        # the current state dict, e.g. {'events': [...]}
snap.next          # tuple of nodes queued to run next; () when the graph is done
snap.config        # includes this checkpoint's checkpoint_id
```

`get_state_history` returns every checkpoint for the thread, newest first — the raw material for debugging and **time travel**:

```python
for snap in app.get_state_history(cfg_a):
    ckpt_id = snap.config["configurable"]["checkpoint_id"]
    print(ckpt_id, snap.next, snap.values)
```

To **resume or fork from a past checkpoint**, pass that checkpoint's config (which carries its `checkpoint_id`) back into `invoke`. The graph re-runs from that point, creating a new branch off the old timeline:

```python
history = list(app.get_state_history(cfg_a))
past = history[2]                 # some earlier checkpoint
app.invoke(None, past.config)     # re-run from there → forks a new branch
```

This is how you reproduce a bug ("what did the agent see at step 3?") and how you let a user rewind and try a different path without destroying the original.

---

## Human-in-the-Loop with `interrupt()`

Some actions should not happen without a human's say-so: issuing a refund, sending an email, deleting a record. LangGraph's dynamic interrupt lets a node *pause the entire graph*, hand a payload to the caller, and wait — possibly for seconds, possibly for days — until a human responds.

```python
from langgraph.types import interrupt, Command
```

Mechanically: a node calls `interrupt(payload)`. This raises a `GraphInterrupt` that LangGraph catches. The current state is checkpointed, and `invoke` *returns* with a special `__interrupt__` key instead of a finished state. The caller resumes by invoking again with `Command(resume=value)`; `interrupt()` then *returns* `value` and the node continues from that line.

This requires a checkpointer and a `thread_id` — there is nowhere to save the paused state otherwise.

```
invoke(input, cfg) ──► node runs ──► interrupt(payload) raises GraphInterrupt
      │                                     │
      │                              checkpoint saved
      ▼                                     ▼
 returns {"__interrupt__": (Interrupt(value=payload, id=...),)}
      │
   [ human decides, maybe hours later ]
      ▼
invoke(Command(resume=value), cfg) ──► node RE-RUNS from the top;
                                       interrupt() RETURNS value ──► continues
```

### Complete example: an approval gate

```python
from typing import TypedDict
from langgraph.graph import StateGraph, START, END
from langgraph.checkpoint.memory import MemorySaver
from langgraph.types import interrupt, Command


class ApprovalState(TypedDict):
    amount: int
    status: str


def request_approval(state: ApprovalState) -> dict:
    # PAUSE here. The payload is surfaced to the caller as an Interrupt.
    decision = interrupt({
        "question": "Approve this refund?",
        "amount": state["amount"],
    })
    # Execution resumes HERE, with `decision` == the value from Command(resume=...)
    if decision == "approve":
        return {"status": "approved"}
    if isinstance(decision, dict) and decision.get("action") == "edit":
        return {"status": "approved", "amount": decision["amount"]}
    return {"status": "rejected"}


def act(state: ApprovalState) -> dict:
    return {"status": "refund_sent" if state["status"] == "approved" else "no_action"}


builder = StateGraph(ApprovalState)
builder.add_node("request_approval", request_approval)
builder.add_node("act", act)
builder.add_edge(START, "request_approval")
builder.add_edge("request_approval", "act")
builder.add_edge("act", END)

app = builder.compile(checkpointer=MemorySaver())
cfg = {"configurable": {"thread_id": "refund-42"}}

# First invoke runs until interrupt() fires, then returns — the graph is PAUSED.
result = app.invoke({"amount": 500, "status": "pending"}, cfg)
print(result["__interrupt__"])
# (Interrupt(value={'question': 'Approve this refund?', 'amount': 500}, id='...'),)

# Confirm the graph is parked on the approval node.
print(app.get_state(cfg).next)      # ('request_approval',)

# A human reviews the payload, then we resume with their decision.
final = app.invoke(Command(resume="approve"), cfg)
print(final["status"])              # refund_sent
```

### Approve / reject / edit

The value you pass to `Command(resume=...)` is whatever your node expects — that single channel carries the human's intent:

| Pattern | Resume value | Node behavior |
|---------|--------------|---------------|
| **Approve** | `"approve"` | proceed as planned |
| **Reject** | `"reject"` | set a rejected status, skip the action |
| **Edit** | `{"action": "edit", "amount": 250}` | apply the human's correction, then proceed |

> **Idempotency warning.** On resume, the interrupting node runs *again from its first line* — only `interrupt()` itself short-circuits to return the resume value. Any code *before* the `interrupt()` call executes a second time. Never put a side effect (charge a card, send an email) above the interrupt. Do the gating first, perform the irreversible action only in a *downstream* node (`act` above), so it runs exactly once after approval.

---

## Static Breakpoints: `interrupt_before` / `interrupt_after`

Before dynamic `interrupt()`, the way to pause was to declare breakpoints at compile time:

```python
app = builder.compile(checkpointer=saver, interrupt_before=["act"])
```

This pauses the graph *before* the `act` node every run. You inspect state with `get_state`, optionally patch it with `update_state`, then resume with `app.invoke(None, cfg)` (note: `None` input, not a `Command`).

| | `interrupt_before` / `interrupt_after` | `interrupt()` |
|--|----------------------------------------|---------------|
| Where defined | at `compile`, by node name | inside a node, at runtime |
| Payload to human | none (you read state yourself) | the arbitrary value you pass |
| Conditional? | always pauses at that node | pause only when your logic decides to |
| Resume call | `invoke(None, cfg)` | `invoke(Command(resume=v), cfg)` |

Reach for static breakpoints when debugging or when a whole node is always a gate. Reach for dynamic `interrupt()` for real human-in-the-loop — it carries a payload and fires conditionally.

---

## Streaming for UX

A paused-or-running graph still needs to show the user *something*. `stream()` yields incrementally as the graph executes; the `stream_mode` picks what each yielded item contains:

```python
# "updates": only what each node returned this super-step (compact, great for logs)
for chunk in app.stream({"events": []}, cfg_a, stream_mode="updates"):
    print(chunk)     # {'record': {'events': ['step-0']}}

# "values": the FULL state after each super-step (great for a live UI mirror)
for state in app.stream({"events": []}, cfg_a, stream_mode="values"):
    print(state)     # {'events': [...]}  ← grows each step
```

| `stream_mode` | Each item is | Use for |
|---------------|--------------|---------|
| `"values"` | the complete state after every super-step | mirroring full state into a UI |
| `"updates"` | only the node name → its returned update | progress logs, minimal payloads |
| `"messages"` | LLM tokens as they are generated (plus metadata) | token-by-token chat streaming |

`"messages"` is the one that makes a chat feel alive — it emits each token from a chat model inside a node as it arrives, instead of waiting for the node to finish. Use `"updates"` to drive a "Step 3 of 5: searching…" indicator cheaply.

---

## Durable Execution: Crash-Safe, Resumable Agents

Put it together and you get **durable execution**. Because a checkpoint is written after every super-step, a process that dies mid-run has already persisted everything up to the last completed step. On restart, invoking the same `thread_id` resumes from that checkpoint — the completed nodes are not re-run.

```
step 0 ✔ checkpoint   step 1 ✔ checkpoint   step 2 ✗ CRASH
                                    │
                        restart → invoke(thread_id) resumes at step 2
                        (steps 0 and 1 are NOT re-executed)
```

Two rules make this safe:

1. **Nodes should be idempotent at the step boundary.** A node *interrupted and resumed*, or re-run after a crash before its checkpoint landed, may execute twice. Make writes idempotent (upserts, keyed by a request id) or guard them behind a status check so a retry is harmless.
2. **Keep irreversible side effects in their own downstream node**, gated by state your approval/validation node set — the same discipline the interrupt idempotency warning demanded. One effect, one node, after the gate.

This is what lets a LangGraph agent run a multi-hour research task, survive a deploy that restarts the pod, and pick up where it left off instead of burning tokens redoing finished work.

---

## Debugging

| Symptom | Likely cause | Fix |
|---------|--------------|-----|
| `interrupt()` raises instead of pausing / `Command(resume=...)` errors | graph compiled without a checkpointer, or no `thread_id` in config | always `compile(checkpointer=saver)` and pass `{"configurable": {"thread_id": ...}}` |
| State resets every invoke instead of accumulating | missing reducer — a default channel overwrites; you re-sent the same input | use `Annotated[list, operator.add]` (or `add_messages`) and let the thread carry state |
| Two "conversations" bleed into each other | both invokes used the same `thread_id` | give each conversation its own `thread_id`; threads are the isolation boundary |
| A side effect (email, charge) happens twice | effect lives *above* an `interrupt()`, so it re-runs on resume | move the effect to a downstream node gated by approved status; make it idempotent |
| Resume does nothing / returns the interrupt again | resumed with a plain `invoke(input)` instead of `invoke(Command(resume=v), cfg)` | pass a `Command(resume=...)`; for static breakpoints resume with `invoke(None, cfg)` |
| State vanishes after the process restarts | `MemorySaver` is in-process only | switch to `SqliteSaver` or `PostgresSaver` — same graph, durable store |
| `get_state(cfg).next` is empty when you expected a pause | the graph already ran to `END`; the interrupt never fired | check the node's branch logic; confirm the interrupt line is actually reached |

> **War story.** A refund agent shipped with `interrupt()` for human approval — correct in staging, catastrophic in production. The node fetched the order, *charged the reversal*, then called `interrupt()` for a human to confirm. In staging, reviewers always approved within seconds and nobody noticed. In production, a reviewer rejected a refund — but the reversal had already fired *before* the interrupt, and on the earlier approvals the charge had fired on the *first* pass and then again when the node re-ran on resume. Double refunds. The fix was two lines of structure, not logic: the approval node now only sets `status`, and a separate downstream `issue_refund` node (gated on `status == "approved"`, keyed by order id for idempotency) performs the single irreversible call. **On resume, the interrupting node runs again from the top — everything above `interrupt()` is not a checkpoint, it is code that executes twice.**

---

## Checkpoint

You're ready for the challenges when you can, without looking anything up:

1. Define a checkpoint and a super-step, and explain what the checkpointer writes and when.
2. Enable persistence on a compiled graph and explain what `MemorySaver` trades away versus `SqliteSaver`/`PostgresSaver`.
3. Explain what a `thread_id` is, why re-invoking one accumulates state, and why a different `thread_id` is isolated — and why a reducer is required for accumulation to actually happen.
4. Use `get_state` to read `.values` and `.next`, and describe how `get_state_history` plus a past checkpoint's config enables time travel / forking.
5. Write a node that calls `interrupt(payload)`, describe the `__interrupt__` the first `invoke` returns, and resume it with `Command(resume=value)` — naming the checkpointer + `thread_id` prerequisite.
6. Show approve / reject / edit as three different resume values, and explain why an irreversible side effect must never sit above the `interrupt()` call.
7. Contrast `interrupt_before`/`interrupt_after` (static, compile-time, `invoke(None)` to resume) with dynamic `interrupt()` (runtime, carries a payload, `Command(resume=...)`).
8. Pick the right `stream_mode` for a progress log, a full-state UI mirror, and token-by-token chat — and explain why checkpointing is what makes a crashed long-running agent resumable.

➡ Next up: **Multi-Agent Orchestration** — one graph calling another, and how persistence scopes across a supervisor and its workers.
