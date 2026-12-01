# Solution — Persist State with a Checkpointer

## The complete implementation

```python
def build_app(checkpointer):
    g = StateGraph(State)
    g.add_node("step", step)
    g.add_edge(START, "step")
    g.add_edge("step", END)
    return g.compile(checkpointer=checkpointer)      # <-- the whole lesson


def bump(app, thread_id: str) -> dict:
    config = {"configurable": {"thread_id": thread_id}}
    return app.invoke({"count": 1, "history": []}, config=config)
```

## Why each piece is correct

**`compile(checkpointer=...)` is the only structural change.**
The graph wiring is identical to a stateless graph. Passing a checkpointer tells
LangGraph to persist a snapshot of state after each super-step, keyed by the
`thread_id` in the invocation config. Nothing else about the nodes or edges
changes — persistence is a cross-cutting concern the runtime handles.

**`thread_id` lives under `configurable`.**
```python
{"configurable": {"thread_id": thread_id}}
```
This nesting is mandatory. LangGraph reads run-scoped settings from
`config["configurable"]`; a `thread_id` placed at the top level is ignored, the
checkpointer has no key to load, and every invoke silently starts fresh — the
#1 "my memory isn't working" bug.

**Accumulation is the reducer's job, not yours.**
Each `bump` passes `{"count": 1}`. Because `count` is
`Annotated[int, operator.add]`, LangGraph merges that `1` into the *persisted*
count via the reducer before the node runs:

```
thread "alice":
  bump 1:  persisted {}      + input count=1  -> count=1 ; node appends 1 -> history=[1]
  bump 2:  persisted count=1 + input count=1  -> count=2 ; node appends 2 -> history=[1,2]
  bump 3:  persisted count=2 + input count=1  -> count=3 ; node appends 3 -> history=[1,2,3]

thread "bob":
  bump 1:  persisted {}      + input count=1  -> count=1 ; node appends 1 -> history=[1]
```

Different `thread_id` → different stored snapshot → full isolation. That's
`test_threads_are_isolated`.

**`get_state` reads the latest snapshot.**
`app.get_state(config)` returns a `StateSnapshot`; `.values` is the stored state
dict, `.next` is the tuple of nodes queued to run next (empty when the graph has
reached `END`). This is the read side of the checkpointer and the basis of
LangGraph Studio's time-travel view.

## What this unlocks

| Capability | How the checkpointer enables it |
|------------|--------------------------------|
| Multi-turn chat | each user turn is an invoke on the same `thread_id`; history persists |
| Crash recovery | after a restart, re-invoke the thread; it resumes from the last checkpoint |
| Human-in-the-loop | `interrupt()` pauses and saves; resuming re-loads and continues (next challenge) |
| Time-travel debugging | `get_state_history(config)` lists every past checkpoint to inspect or fork from |

## Production note

Swap `MemorySaver()` for `SqliteSaver.from_conn_string("checkpoints.db")` or
`PostgresSaver` and the same graph now survives process restarts and scales
across workers — the graph code doesn't change at all. Keep nodes **idempotent**:
on resume a node may re-run from the start of its super-step, so side effects
(sending email, charging a card) should be guarded against double-execution.

## Apply and verify

```bash
cd ~/.kube-dojo-work/05-checkpointing-threads
# paste build_app() and bump() into app.py, then:
.venv/bin/pytest tests/ -v
bash courses/course-51-langchain-langgraph/challenges/05-checkpointing-threads/verify.sh
```
