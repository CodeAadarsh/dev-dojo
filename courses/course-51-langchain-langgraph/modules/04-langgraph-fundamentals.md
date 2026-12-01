# LangGraph Fundamentals

> **Module 04 · Course 51** — LCEL gave you a DAG: data flows one way, edges never loop back, the graph runs to completion in a single pass. But an agent that reasons, acts, observes, and *reasons again* is not a DAG — it is a cyclic state machine. LangGraph is the engine for exactly that: shared mutable state threaded through nodes, edges that can point backward, and a router that decides each step whether to loop or halt.

In modules 1–3 you composed Runnables with `|`. A chain is a pipe: `prompt | model | parser` — every token flows left to right and the computation terminates when the last Runnable returns. That topology is a **directed acyclic graph**, and "acyclic" is the whole point, not an implementation detail. You cannot express "call the model, inspect its output, and if it asked for a tool, run the tool and call the model again" in LCEL without ugly recursion hacks, because that control flow *is a cycle*. LangGraph adds the missing primitive: a graph you are allowed to walk in circles.

---

## Why a Graph and Not a Chain

The ReAct loop from Course 27 is the canonical shape:

```
          ┌─────────────────────────────────┐
          │                                 │
          ▼                                 │
  ┌───────────────┐   wants tool?   ┌──────────────┐
  │  call_model   │────── yes ──────▶│  run_tools   │
  └───────────────┘                 └──────┬───────┘
          │                                │
          │ no (final answer)              │ (append observation,
          ▼                                │  go reason again)
        [ END ]                            └────────────────┘
```

That backward edge from `run_tools` to `call_model` is illegal in a DAG. It is the defining feature of an agent. LangGraph models three things a chain cannot:

| Capability | LCEL (DAG) | LangGraph (state machine) |
|------------|-----------|---------------------------|
| **Cycles** | No — edges never return | Yes — an edge may point to an earlier node |
| **Branching on runtime data** | Only via `RunnableBranch`, still acyclic | First-class conditional edges with a router function |
| **Shared mutable state** | Values thread through; no shared object | A single state dict every node reads and updates |
| **Partial progress / resumability** | Re-run from scratch | Checkpointed state can pause and resume |

Think of LangGraph as a **typed state machine**: a set of nodes (transition functions), a set of edges (allowed transitions), and a state object that is the machine's memory. Running the graph means repeatedly: pick the current node, run it, merge its output into state, consult the edges to find the next node — until you reach `END`.

---

## State: the Shared Memory

Every LangGraph graph is parameterized by a **state schema**. The schema is a `TypedDict` (most common), a Pydantic model, or a dataclass. It declares the fields that flow through the machine.

```python
from typing import TypedDict

class State(TypedDict):
    question: str
    category: str
    answer: str
```

Two rules define the entire data model, and getting them wrong is the number-one source of LangGraph confusion:

1. **The full state is passed to every node.** A node receives the current state dict as its only argument.
2. **A node returns a *partial* dict, which is merged into state.** You do not return the whole state; you return only the keys you changed. LangGraph applies them.

```python
def classify(state: State) -> dict:
    # reads state["question"], writes state["category"]
    q = state["question"]
    category = "billing" if "refund" in q.lower() else "general"
    return {"category": category}      # partial update, not the full State
```

The node above never mentions `question` or `answer` in its return value — those keys are untouched and survive unchanged. This is the mental model to internalize: **a node is a pure-ish function `State -> partial update`.**

---

## Reducers: Append vs Overwrite (the one concept that matters most)

Here is the question that trips up everyone: when a node returns `{"category": "billing"}`, what happens to the *old* value of `category`?

**By default, it is overwritten.** The new value replaces the old one. For a scalar like `category` that is exactly what you want.

But consider a `messages` field that accumulates a conversation. If every node *overwrites* `messages`, you lose history on every step — the agent forgets everything but the last node's output. You want these updates to **append**, not replace. You control this per-field with a **reducer**: a function `(old_value, new_value) -> merged_value` attached to the field via `typing.Annotated`.

```python
import operator
from typing import Annotated, TypedDict
from langgraph.graph.message import add_messages
from langchain_core.messages import AnyMessage

class State(TypedDict):
    # default reducer: overwrite
    category: str
    # operator.add reducer: new list is concatenated onto the old
    log: Annotated[list[str], operator.add]
    # add_messages: append + dedupe/update messages by id
    messages: Annotated[list[AnyMessage], add_messages]
```

The reducer is the *only* thing that changes behavior. Same node return, different merge:

| Field declaration | Old value | Node returns | Resulting state |
|-------------------|-----------|--------------|-----------------|
| `category: str` (no reducer) | `"general"` | `{"category": "billing"}` | `"billing"` — **replaced** |
| `log: Annotated[list, operator.add]` | `["a", "b"]` | `{"log": ["c"]}` | `["a", "b", "c"]` — **appended** |
| `messages: Annotated[list, add_messages]` | `[Human("hi")]` | `{"messages": [AI("hello")]}` | `[Human("hi"), AI("hello")]` — **appended** |

`operator.add` works for any type that supports `+` (lists, strings, numbers). `add_messages` is the message-aware reducer from `langgraph.graph.message`: it appends by default, but if a returned message carries the same `id` as an existing one it *updates in place* instead of duplicating — which is what you want when a node edits a prior message.

> **Rule of thumb.** Scalars that represent "the current X" (a category, a status, a counter you overwrite) take no reducer. Anything that represents "the history of X" (messages, logs, accumulated results) needs `operator.add` or `add_messages`. If your agent "forgets" earlier steps, you forgot a reducer.

---

## Nodes and Edges: Wiring the Machine

A **node** is a plain Python function `def node(state) -> dict`. You register it with a name:

```python
from langgraph.graph import StateGraph, START, END

graph = StateGraph(State)

graph.add_node("classify", classify)
graph.add_node("answer_billing", answer_billing)
graph.add_node("answer_general", answer_general)
```

The node name (a string) is what edges refer to — it is distinct from the function's `__name__`. `START` and `END` are sentinel nodes: `START` is where every run begins, `END` is where it terminates. A **normal edge** is an unconditional transition:

```python
graph.add_edge(START, "classify")       # entry point
graph.add_edge("answer_billing", END)    # these nodes are terminal
graph.add_edge("answer_general", END)
```

Reading those three lines as a diagram:

```
 [START] ──▶ classify ──?──▶ answer_billing ──▶ [END]
                       └───▶ answer_general ──▶ [END]
```

The `?` is the decision we have not wired yet. That is a conditional edge.

---

## Conditional Edges: Branching on State

A **conditional edge** runs a *router function* after a node completes. The router reads the state and returns a string; LangGraph maps that string to the next node.

```python
def route_by_category(state: State) -> str:
    # pure routing logic — reads state, returns a routing key
    return "billing" if state["category"] == "billing" else "general"

graph.add_conditional_edges(
    "classify",              # after this node runs...
    route_by_category,       # ...call this router...
    {                        # ...and map its return value to a node:
        "billing": "answer_billing",
        "general": "answer_general",
    },
)
```

The router returns a **key**, and the mapping dict translates that key to a node name. This indirection lets the router speak a small vocabulary (`"billing"`, `"general"`) decoupled from node names.

There is a simpler form: if the router returns an actual **node name** (or `END`) directly, you can omit the mapping dict entirely.

```python
def route_or_finish(state: State) -> str:
    if state["answer"]:
        return END               # returning the sentinel is legal
    return "answer_general"      # or a node name directly

graph.add_conditional_edges("classify", route_or_finish)
```

> **Pitfall.** The router must return a value that is a key in the mapping (or, in the short form, a real node name / `END`). Return anything else and you get a runtime error at that step. Keep routers pure and total: handle every branch, and prefer an explicit `else` that routes somewhere safe over an implicit fall-through that returns `None`.

---

## Cycles: the Agent Loop as a Graph

Now the payoff. A cycle is just a normal edge pointing **backward** plus a conditional edge that decides whether to go around again or exit. Here is the ReAct loop expressed structurally:

```python
def should_continue(state: State) -> str:
    last = state["messages"][-1]
    # if the model asked to call tools, loop; otherwise we're done
    if getattr(last, "tool_calls", None):
        return "tools"
    return END

graph.add_node("agent", call_model)
graph.add_node("tools", run_tools)

graph.add_edge(START, "agent")
graph.add_conditional_edges("agent", should_continue, {"tools": "tools", END: END})
graph.add_edge("tools", "agent")       # ← the back-edge that makes it a cycle
```

```
            ┌──────────────────────────────┐
            │                              │
            ▼                              │
  [START] ─▶ agent ──should_continue?──┐   │
                                       │   │
                   ┌─── "tools" ───────┘   │
                   ▼                       │
                 tools ────────────────────┘   (append observations, reason again)
                   
            agent ──── END ───▶ [END]      (model emitted a final answer)
```

The graph has no idea how many times it will traverse that cycle — that depends on runtime model behavior. Which raises an obvious danger: **what stops an infinite loop?**

### The Recursion Limit Is Your Budget

LangGraph counts **super-steps** (one "tick" of the machine — each node execution in the walk) and aborts when the count exceeds `recursion_limit`, raising `GraphRecursionError`. The default is **25**.

```python
from langgraph.errors import GraphRecursionError

try:
    result = app.invoke(initial_state, config={"recursion_limit": 10})
except GraphRecursionError:
    # the loop ran 10 super-steps without reaching END — treat as budget exhaustion
    result = {"answer": "I couldn't complete this within the step budget."}
```

Treat `recursion_limit` exactly like `max_steps` from Course 27's agent loop: it is a hard ceiling that converts a runaway loop into a catchable error instead of a hang. Raising the limit when you hit it is almost always treating a symptom — the real fix is usually a router that terminates sooner. Note it is a *recursion* limit by name but a *total super-step* budget by behavior; a wide fan-out graph can hit it without any cycle at all.

---

## Compiling and Running

A `StateGraph` is a blueprint. You must **compile** it into a runnable application before use:

```python
app = graph.compile()
```

`compile()` validates the topology (every node reachable, edges point to real nodes) and returns an object that is itself a Runnable — so it slots into LCEL pipelines and exposes `.invoke`, `.stream`, `.batch`, and their async variants, just like everything in modules 1–3.

```python
final_state = app.invoke({"question": "I want a refund", "category": "", "answer": ""})
print(final_state["answer"])
```

`invoke` runs the machine to `END` and returns the **final accumulated state** (the whole dict, not a partial). For long-running graphs you usually want to watch progress with `.stream()`, which yields after each super-step. `stream_mode` controls what each chunk contains:

| `stream_mode` | Each chunk is... | Use when |
|---------------|------------------|----------|
| `"values"` | the **full state** after the step | you want a running snapshot of everything |
| `"updates"` | only the **partial update** `{node_name: delta}` | you want to see *which node did what* |

```python
# updates mode: one chunk per node, showing only what that node changed
for chunk in app.stream(initial_state, stream_mode="updates"):
    for node_name, delta in chunk.items():
        print(f"{node_name} -> {delta}")
```

---

## A Complete, Runnable Example

A minimal classify-then-route graph — no LLM required, so it runs deterministically and mirrors the course's `stategraph-routing` challenge. It classifies a support question, branches to one of two responder nodes, and logs each step through an `operator.add` reducer so you can watch state accumulate.

```python
import operator
from typing import Annotated, TypedDict
from langgraph.graph import StateGraph, START, END


class State(TypedDict):
    question: str
    category: str          # overwritten (no reducer)
    answer: str            # overwritten
    trail: Annotated[list[str], operator.add]   # appended (reducer)


def classify(state: State) -> dict:
    q = state["question"].lower()
    if any(w in q for w in ("refund", "charge", "invoice", "bill")):
        category = "billing"
    else:
        category = "general"
    return {"category": category, "trail": [f"classified as {category}"]}


def answer_billing(state: State) -> dict:
    return {
        "answer": "Routing you to Billing: refunds post in 5–7 business days.",
        "trail": ["handled by billing"],
    }


def answer_general(state: State) -> dict:
    return {
        "answer": "Thanks for reaching out — here's some general help.",
        "trail": ["handled by general"],
    }


def route_by_category(state: State) -> str:
    # returns a routing KEY, mapped to a node below
    return state["category"]


# --- build the machine ---
graph = StateGraph(State)
graph.add_node("classify", classify)
graph.add_node("answer_billing", answer_billing)
graph.add_node("answer_general", answer_general)

graph.add_edge(START, "classify")
graph.add_conditional_edges(
    "classify",
    route_by_category,
    {"billing": "answer_billing", "general": "answer_general"},
)
graph.add_edge("answer_billing", END)
graph.add_edge("answer_general", END)

app = graph.compile()

# --- run it ---
result = app.invoke({"question": "Where is my refund?",
                     "category": "", "answer": "", "trail": []})

print(result["category"])   # billing
print(result["answer"])     # Routing you to Billing: ...
print(result["trail"])      # ['classified as billing', 'handled by billing']
```

The topology this produces:

```
  [START]
     │
     ▼
  classify ──route_by_category──┬── "billing" ─▶ answer_billing ─▶ [END]
                                └── "general" ─▶ answer_general ─▶ [END]
```

Note how `trail` *accumulates* (`['classified as billing', 'handled by billing']`) while `category` and `answer` hold only their latest values. That difference is the reducer, and nothing else.

---

## Debugging

| Symptom | Likely cause | Fix |
|---------|--------------|-----|
| State "forgets" earlier values; a list only ever holds the last node's output | Field has no reducer, so each update overwrites | Annotate the field with `operator.add` (lists) or `add_messages` (message lists) |
| `GraphRecursionError` on an agent graph | A cycle never reaches `END` — the router keeps returning the loop branch | Fix the terminating condition in the router; raising `recursion_limit` only delays the hang |
| `KeyError` inside a node for a field you expect | Node read a key that no prior node has written yet | Initialize every field in the input dict to `invoke`, or give the field a sensible default and guard the read |
| Router error: value is not a valid branch | Router returned a string that is not a key in the mapping (or not a real node name in the short form) | Make the router total — cover every case with an explicit `else`; the returned key must exist in the mapping dict |
| `compile()` raises about an unreachable or dangling node | A node has no incoming edge, or an edge names a node that was never added | Every node needs a path from `START`; check for typos in node-name strings |
| Node mutates `state["log"].append(x)` and the change behaves oddly | In-place mutation bypasses the reducer and is not the LangGraph contract | Return a partial dict (`{"log": [x]}`) and let the reducer merge — never mutate the incoming state in place |
| `invoke` returns a partial dict, not the whole state | Misreading a *node's* return for the *graph's* return | Nodes return partials; `app.invoke` returns the full accumulated state — read the right one |

> **War story.** An agent graph kept dying with `GraphRecursionError` in production. The on-call engineer bumped `recursion_limit` from 25 to 100; the hangs got longer and the bill went up. The real bug was a `should_continue` router that checked `last.tool_calls` but the tool node returned messages without clearing the previous turn's tool-call flag — so the condition was *always* true and the graph never routed to `END`. The cycle was structurally correct; the terminating predicate was wrong. The fix was one line in the router, not a bigger budget. **In LangGraph, almost every "infinite loop" is a router that can't say stop.**

---

## Checkpoint

You're ready for the challenges when you can, without looking anything up:

1. Explain why an LCEL chain is a DAG and why an agent loop fundamentally cannot be one — name the specific graph property that differs.
2. State the two rules of LangGraph state: what a node *receives* and what a node *returns*, and what happens to keys a node doesn't mention.
3. Define a reducer, and predict the resulting state for a field with no reducer vs. one annotated `operator.add` given the same node return — the single most important concept in this module.
4. Say when you'd reach for `add_messages` instead of `operator.add`, and what `add_messages` does when a returned message reuses an existing `id`.
5. Wire a conditional edge two ways: the mapping-dict form (`add_conditional_edges(node, router, {...})`) and the short form where the router returns a node name or `END` directly.
6. Draw the ReAct agent loop as a LangGraph: identify the back-edge that creates the cycle and the conditional edge that decides "loop again or `END`."
7. Explain what `recursion_limit` counts, what it raises when exceeded (`GraphRecursionError`), and why raising it is usually the wrong fix.
8. Contrast `stream_mode="values"` and `stream_mode="updates"`, and state what `app.invoke` returns versus what a single node returns.

➡ Next up: **Persistence & Checkpointing** — once state is a first-class object, you can snapshot it, pause a graph mid-run, and resume it hours later with full memory intact.
