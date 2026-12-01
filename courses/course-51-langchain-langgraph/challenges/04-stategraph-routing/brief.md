# Route with a LangGraph StateGraph

LCEL chains are directed *acyclic* graphs — great for `prompt | model | parser`, useless the moment you need "if the question is about billing, go here; otherwise go there," or a loop. **LangGraph** is the other half of the ecosystem: a state machine where you declare nodes, edges, and — crucially — *conditional* edges that branch on the current state.

This challenge is the smallest honest LangGraph app: a support-triage graph that classifies a question, then routes it to exactly one of two responder nodes. You'll write the router and wire the graph.

## Context

`setup.sh` plants:

```
~/.kube-dojo-work/04-stategraph-routing/
├── graph.py           # State + 3 nodes provided; implement route() and build_graph()
└── tests/
    └── test_graph.py  # 3 tests
```

The `State` is a `TypedDict`. The `trail` field is declared `Annotated[list, operator.add]` — a **reducer** that makes each node's `{"trail": [...]}` return value *append* instead of overwrite. That append-trail is how the tests prove which nodes actually ran.

## Prerequisites

```bash
cd ~/.kube-dojo-work/04-stategraph-routing
python3 -m venv .venv && . .venv/bin/activate
pip install langchain-core langgraph pytest
```

## Mission

The nodes (`classify`, `billing_node`, `general_node`) are provided. Implement:

### 1. `route(state)`

Return the routing key — `"billing"` or `"general"` — by reading the `category` that `classify` set on the state.

### 2. `build_graph()`

Wire and compile:

```
START ──▶ classify ──route()──▶ { billing | general } ──▶ END
```

- add nodes `"classify"`, `"billing"`, `"general"`
- `add_edge(START, "classify")`
- `add_conditional_edges("classify", route, {"billing": "billing", "general": "general"})`
- `add_edge("billing", END)` and `add_edge("general", END)`
- return `graph.compile()`

## The exact conditions `verify.sh` checks

| Test | What it asserts |
|------|-----------------|
| `test_routes_to_billing` | a "refund/charge" question → `category="billing"`, billing answer, `trail == ["classify", "billing"]` |
| `test_routes_to_general` | a generic question → `category="general"`, general answer, `trail == ["classify", "general"]` |
| `test_only_one_branch_runs` | the non-selected branch never appears in `trail` |

## Why conditional edges (and reducers) matter

A normal `add_edge(a, b)` is an unconditional "then." A **conditional edge** calls your router function with the live state and uses its return value to pick the next node from a mapping — that's branching. Because only the selected branch executes, `trail` ends with `["classify", "billing"]` *or* `["classify", "general"]`, never both.

The reducer is the other half of the lesson. Without `Annotated[list, operator.add]`, the second node's `{"trail": [...]}` would *replace* the first node's value and you'd lose the history. Reducers are how LangGraph accumulates state — message lists, scratchpads, tool results — across the super-steps of a run. Get the reducer wrong and state silently clobbers itself; it's the single most common LangGraph bug.

## Verify

```bash
bash courses/course-51-langchain-langgraph/challenges/04-stategraph-routing/verify.sh
```

All three tests green → flag printed.
