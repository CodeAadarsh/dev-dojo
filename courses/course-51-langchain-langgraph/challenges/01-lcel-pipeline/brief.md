# Compose a Chain with LCEL

A teammate's first LangChain PR looks like this:

```python
def summarize(text):
    prompt = f"Summarize the following text:\n\n{text}"
    msg = model.invoke(prompt)
    return msg.content.strip().upper()
```

It works — until you need to run it over 10,000 documents (no batching), stream tokens to a UI (no streaming), add a retry on rate-limit (hand-rolled), or unit-test it without burning API credits (impossible — the model is hard-wired). Every one of those is free if you express the same logic as an **LCEL chain** instead of imperative glue.

This challenge is the "hello world" of the LangChain Expression Language: you'll build the exact same summarizer as a composed `Runnable`, then fan one input out to three parallel branches.

## Context

`setup.sh` plants a work directory:

```
~/.kube-dojo-work/01-lcel-pipeline/
├── pipeline.py        # implement build_pipeline() and build_fanout()
└── tests/
    └── test_pipeline.py  # 4 tests, all must pass
```

No cluster, no network, no API key. The tests inject a `FakeListChatModel(responses=[...])` — a deterministic chat model that returns its canned responses in order — so your chain is exercised exactly like a real one, but the output is predictable.

## Prerequisites

```bash
cd ~/.kube-dojo-work/01-lcel-pipeline
python3 -m venv .venv && . .venv/bin/activate
pip install langchain-core langgraph pytest
```

## Mission

Implement two functions in `pipeline.py`. **Build and return the chains — do not call `.invoke()` inside them.**

### 1. `build_pipeline(model)`

Return an LCEL chain that pipes together, in order:

1. a `PromptTemplate` for `"Summarize the following text:\n\n{text}"`
2. the injected `model`
3. a `StrOutputParser` (turns the `AIMessage` into a plain `str`)
4. a normalization step — `.strip()` then `.upper()` — via `RunnableLambda`

So `build_pipeline(model).invoke({"text": "..."})` returns a normalized `str`.

### 2. `build_fanout(model)`

Return a chain that sends the **same** input to three branches in parallel and returns a dict:

| key | value |
|-----|-------|
| `"summary"` | the full `build_pipeline(model)` result (`str`) |
| `"length"` | the integer length of that summary |
| `"original"` | the untouched input dict (use `RunnablePassthrough`) |

Use `RunnableParallel` (or the equivalent dict literal).

## The exact conditions `verify.sh` checks

| Test | What it asserts |
|------|-----------------|
| `test_returns_runnable` | both functions return a `Runnable` (you composed, not executed) |
| `test_invoke_normalizes` | `invoke({"text": ...})` on `responses=["  a short summary  "]` returns `"A SHORT SUMMARY"` |
| `test_batch_preserves_order` | `.batch([...], config={"max_concurrency": 1})` maps scripted responses 1:1 to inputs |
| `test_fanout_shape` | the fan-out dict has the right `summary`, `length`, and `original` |

## Why this matters

The `|` operator wires Runnables into a `RunnableSequence`. Because every piece implements the same `Runnable` protocol, the composed chain *also* implements it — so you get `.invoke()`, `.batch()`, `.stream()`, and the async variants on the whole pipeline without writing any of them. That uniformity is the entire point of LCEL: you describe *what* flows where, and the runtime handles batching, streaming, concurrency, retries, and fallbacks. The `max_concurrency=1` in the batch test is a reminder that batching is concurrent by default — a detail that matters the moment your steps have side effects or your fake model hands out scripted responses.

## Verify

```bash
bash courses/course-51-langchain-langgraph/challenges/01-lcel-pipeline/verify.sh
```

All four tests green → flag printed.
