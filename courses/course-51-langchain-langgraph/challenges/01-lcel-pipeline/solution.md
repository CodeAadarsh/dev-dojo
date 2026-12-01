# Solution — Compose a Chain with LCEL

## The complete `pipeline.py`

```python
from langchain_core.prompts import PromptTemplate
from langchain_core.output_parsers import StrOutputParser
from langchain_core.runnables import (
    Runnable,
    RunnableLambda,
    RunnableParallel,
    RunnablePassthrough,
)


def build_pipeline(model: Runnable) -> Runnable:
    prompt = PromptTemplate.from_template(
        "Summarize the following text:\n\n{text}"
    )
    normalize = RunnableLambda(lambda s: s.strip().upper())
    return prompt | model | StrOutputParser() | normalize


def build_fanout(model: Runnable) -> Runnable:
    pipeline = build_pipeline(model)
    return RunnableParallel(
        summary=pipeline,
        length=pipeline | RunnableLambda(len),
        original=RunnablePassthrough(),
    )
```

## Why each piece is correct

**The pipe builds a `RunnableSequence`.**
`prompt | model | StrOutputParser() | normalize` is sugar for
`RunnableSequence(prompt, model, StrOutputParser(), normalize)`. Each stage's
output is the next stage's input:

```
{"text": "..."}                     # dict
      │  prompt  (PromptTemplate)
      ▼
PromptValue  ──────────────────────▶ model (chat model)
      │
      ▼
AIMessage                            # has .content
      │  StrOutputParser
      ▼
"  a short summary  "                # plain str
      │  RunnableLambda(strip+upper)
      ▼
"A SHORT SUMMARY"
```

Because `PromptTemplate`, the model, `StrOutputParser`, and `RunnableLambda`
all implement the `Runnable` protocol, the *sequence* is itself a `Runnable` —
which is why `test_returns_runnable` passes and why `.batch()` works with no
extra code.

**`StrOutputParser` before the lambda.**
The model returns an `AIMessage`, not a string. `StrOutputParser` extracts
`.content`, so the lambda receives a `str` and `s.strip().upper()` is valid.
Drop the parser and you'd call `.strip()` on an `AIMessage` → `AttributeError`.

**`RunnableLambda` turns a function into a Runnable.**
Any `callable` can join a chain once wrapped. `RunnableLambda(len)` in the
fan-out is the same trick — `len` applied to the summary string yields the
integer length.

**`RunnableParallel` fans one input to many branches.**
All three branches receive the identical `{"text": ...}` input and run
(logically) in parallel; their results are collected into a dict under the
given keys. `RunnablePassthrough()` returns its input unchanged, which is how
`"original"` echoes the input dict.

## The payoff: batching, streaming, async — for free

```python
chain = build_pipeline(model)
chain.invoke({"text": "..."})                 # one
chain.batch([{"text": "a"}, {"text": "b"}])   # many (concurrent by default)
for tok in chain.stream({"text": "..."}):     # token stream
    ...
await chain.ainvoke({"text": "..."})          # async
```

The test pins `config={"max_concurrency": 1}` on the batch call precisely
because `.batch()` is concurrent by default — with a scripted
`FakeListChatModel`, concurrent calls could consume the canned responses out of
order. In production that same knob caps how many requests you fire at your
model provider at once.

## Apply and verify

```bash
cd ~/.kube-dojo-work/01-lcel-pipeline
# paste the solution into pipeline.py, then:
.venv/bin/pytest tests/ -v
bash courses/course-51-langchain-langgraph/challenges/01-lcel-pipeline/verify.sh
```
