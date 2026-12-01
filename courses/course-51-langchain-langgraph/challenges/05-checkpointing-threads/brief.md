# Persist State with a Checkpointer

A chatbot that forgets everything the instant each request returns isn't a conversation — it's a search box. Multi-turn memory, resuming after a crash, pausing for human approval, time-travel debugging: all of it rests on one LangGraph primitive, the **checkpointer**. Compile a graph with a checkpointer and pass a `thread_id`, and the graph snapshots its state after every step and reloads it on the next invocation of that thread.

This challenge makes the behavior unmistakable: you'll build a counter that accumulates across separate `.invoke()` calls on the same thread, while a different thread stays at zero.

## Context

`setup.sh` plants:

```
~/.kube-dojo-work/05-checkpointing-threads/
├── app.py            # State + node provided; implement build_app() and bump()
└── tests/
    └── test_app.py   # 3 tests, using MemorySaver
```

The `State` uses reducers: `count` is `Annotated[int, operator.add]` (each invoke's `{"count": 1}` adds), and `history` is `Annotated[list, operator.add]` (the node appends the running total). The provided `step` node records the running `count` into `history`.

## Prerequisites

```bash
cd ~/.kube-dojo-work/05-checkpointing-threads
python3 -m venv .venv && . .venv/bin/activate
pip install langchain-core langgraph pytest
```

## Mission

### 1. `build_app(checkpointer)`

Build the graph (`START → step → END`) and compile it **with** the given checkpointer:

```python
graph.compile(checkpointer=checkpointer)
```

### 2. `bump(app, thread_id)`

Invoke the app once for `thread_id`, adding 1 to its persisted count:

- input: `{"count": 1, "history": []}`
- config: `{"configurable": {"thread_id": thread_id}}`

Return the resulting state dict.

## The exact conditions `verify.sh` checks

| Test | What it asserts |
|------|-----------------|
| `test_state_persists_on_same_thread` | three bumps on `"alice"` → counts `1, 2, 3`; final `history == [1, 2, 3]` |
| `test_threads_are_isolated` | after two bumps on `"alice"`, a bump on `"bob"` → `count == 1`, `history == [1]` |
| `test_get_state_reflects_checkpoint` | `app.get_state({"configurable": {"thread_id": "alice"}}).values["count"]` is the accumulated total |

## Why this is the keystone concept

Without a checkpointer, every `.invoke()` starts from the input you pass and the final state is discarded — the graph is stateless. Add a checkpointer and the `thread_id` becomes a conversation handle: each turn's input is merged (through the reducers) into the *persisted* state before the graph runs, and the new state is saved again. That is literally how LangGraph stores chat history, how `get_state`/`get_state_history` enable time-travel debugging, and the precondition for the human-in-the-loop interrupts in the next challenge — `interrupt()` can only pause a graph that has somewhere to save its place.

`MemorySaver` keeps snapshots in process memory (perfect for tests); in production you'd swap in `SqliteSaver` or `PostgresSaver` with no change to the graph — the checkpointer is a pluggable backend.

## Verify

```bash
bash courses/course-51-langchain-langgraph/challenges/05-checkpointing-threads/verify.sh
```

All three tests green → flag printed.
