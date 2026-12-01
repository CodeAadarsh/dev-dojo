# Solution — Route with a LangGraph StateGraph

## The complete implementation

```python
def route(state: State) -> str:
    # classify() already set state["category"] to "billing" or "general"
    return state["category"]


def build_graph():
    g = StateGraph(State)

    g.add_node("classify", classify)
    g.add_node("billing", billing_node)
    g.add_node("general", general_node)

    g.add_edge(START, "classify")
    g.add_conditional_edges(
        "classify",
        route,
        {"billing": "billing", "general": "general"},
    )
    g.add_edge("billing", END)
    g.add_edge("general", END)

    return g.compile()
```

## Why each piece is correct

**`route` reads state, returns a key.**
A conditional-edge router is a plain function `state -> str`. LangGraph calls it
with the current state after `classify` runs, takes the returned string, and
looks it up in the mapping to find the next node. Returning `state["category"]`
works because `classify` set that field and the mapping keys are the same two
strings.

**The mapping is key → node name.**
```python
{"billing": "billing", "general": "general"}
```
The *keys* are what `route` can return; the *values* are node names to jump to.
They happen to match here, but they needn't — you could map
`{"refund": "billing", "other": "general"}` if `route` returned `"refund"`.
If `route` ever returns a key not in the mapping, LangGraph raises at runtime.

**Only the chosen branch executes.**
Because a conditional edge selects exactly one destination, only one responder
node runs. That's why `trail` comes back as `["classify", "billing"]` — two
entries, not three. The `test_only_one_branch_runs` assertion is the proof.

**`compile()` turns the builder into a runnable.**
`StateGraph` is a *builder*; `.compile()` validates the graph (every node
reachable, edges well-formed) and returns a `CompiledStateGraph` that is itself
a `Runnable` — so it has `.invoke()`, `.stream()`, `.batch()`, just like an LCEL
chain.

## How the reducer makes the trail work

`State.trail` is `Annotated[list, operator.add]`. When `classify` returns
`{"trail": ["classify"]}` and then `billing_node` returns `{"trail": ["billing"]}`,
LangGraph applies the reducer:

```
[]                         # initial
+ ["classify"]             # after classify  ->  ["classify"]
+ ["billing"]              # after billing   ->  ["classify", "billing"]
```

Without the reducer, the default behavior is *overwrite*, and you'd end with
`["billing"]` — losing the fact that `classify` ran. Reducers are how every
accumulating field in LangGraph works, including the near-universal
`messages: Annotated[list, add_messages]` for chat state.

## Extending this to a loop

Swap one `add_edge(..., END)` for an edge back to an earlier node plus a
conditional edge that decides "go again or stop," and you have the canonical
agent loop as a graph. The `recursion_limit` (default 25) is the budget that
stops a misrouted graph from cycling forever — the graph-level equivalent of the
`max_steps` from the tool-calling challenge.

## Apply and verify

```bash
cd ~/.kube-dojo-work/04-stategraph-routing
# paste route() and build_graph() into graph.py, then:
.venv/bin/pytest tests/ -v
bash courses/course-51-langchain-langgraph/challenges/04-stategraph-routing/verify.sh
```
