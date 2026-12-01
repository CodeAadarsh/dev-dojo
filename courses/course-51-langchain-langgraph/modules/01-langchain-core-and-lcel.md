# LangChain Core & LCEL

> **Module 01 · Course 51** — LangChain is not a model. It is a composition layer: a small set of protocols that let a prompt, a model, and a parser snap together into one object you can `.invoke()`, `.stream()`, `.batch()`, and `.ainvoke()` without writing any of that plumbing yourself. Learn the `Runnable` protocol and the `|` operator and the rest of the framework stops being magic.

You already call LLM APIs and write prompts. The job here is to stop hand-rolling the glue — retries, fan-out, streaming, async — and understand the one abstraction (`Runnable`) that gives you all of it for free, then to learn how to unit-test the result with **no API key and no network**.

Install the working dependencies:

```bash
pip install "langchain-core==1.8.5" pydantic
# Chat-model provider is optional for this module — every example below runs
# against the in-process fakes. For a real model: pip install langchain-openai
```

> **Why `langchain-core` alone?** `langchain-core` holds the primitives — `Runnable`, messages, prompts, parsers, and the fake models you will test against. Provider packages (`langchain-openai`, `langchain-anthropic`) only add concrete chat-model classes. The entire LCEL mental model lives in core, and core ships the fakes, so you build and test complete chains without ever leaving it.

---

## The Runnable interface

Everything in LCEL is a **`Runnable`** — a uniform protocol every composable object implements. A prompt template is a Runnable. A chat model is a Runnable. An output parser is a Runnable. A plain Python function you wrap is a Runnable. Because they all speak the same protocol, they all compose the same way.

The protocol is four methods (plus streaming/async variants):

| Method | Input → Output | Use |
|--------|----------------|-----|
| `.invoke(x)` | one input → one output | the single synchronous call |
| `.batch([x, y, z])` | list → list | many inputs, parallelised under the hood |
| `.stream(x)` | one input → iterator of chunks | token-by-token output |
| `.ainvoke(x)` / `.abatch` / `.astream` | same, but `await`able | async apps (FastAPI, asyncio) |

```python
from langchain_core.runnables import RunnableLambda

double = RunnableLambda(lambda x: x * 2)

double.invoke(3)            # 6
double.batch([1, 2, 3])     # [2, 4, 6]
list(double.stream(4))      # [8]   (one chunk; it isn't a streaming source)
# await double.ainvoke(5)   # 10    (works even though the lambda is sync)
```

The payoff: **you implement `.invoke()` once (or just wrap a function) and you get `.batch`, `.stream`, `.ainvoke`, `.abatch`, `.astream` for free.** The base class derives the async variants from the sync ones and the batch variants from a thread pool. This is the single most important idea in the framework — the rest of this module is things that are Runnables and ways to combine them.

---

## Chat models and message types

Modern LangChain is **chat-first**. A chat model consumes a *list of messages* and returns one `AIMessage`. The message classes live in `langchain_core.messages`:

```python
from langchain_core.messages import SystemMessage, HumanMessage, AIMessage

messages = [
    SystemMessage(content="You are a terse Kubernetes SRE. Answer in one line."),
    HumanMessage(content="What does CrashLoopBackOff mean?"),
]
# model.invoke(messages) -> AIMessage(content="The container keeps exiting; ...")
```

| Class | Role | Who produces it |
|-------|------|-----------------|
| `SystemMessage` | instructions / persona | you |
| `HumanMessage` | the user turn | you |
| `AIMessage` | the model's reply (has `.content`, `.tool_calls`, `.usage_metadata`) | the model |
| `ToolMessage` | result of a tool call fed back in | you (covered in the tools module) |

You rarely build message lists by hand. Instead you template them.

### Prompt templates

`PromptTemplate` produces a single string; `ChatPromptTemplate` produces a message list. Both are Runnables — their `.invoke()` takes a dict of variables and returns a value ready for the model.

```python
from langchain_core.prompts import ChatPromptTemplate, PromptTemplate

chat_prompt = ChatPromptTemplate.from_messages([
    ("system", "You are a {persona}. Answer in {style}."),
    ("human", "{question}"),
])

chat_prompt.invoke({"persona": "Kubernetes SRE", "style": "one line",
                    "question": "What is a readiness probe?"})
# -> ChatPromptValue(messages=[SystemMessage(...), HumanMessage(...)])

str_prompt = PromptTemplate.from_template("Summarise in {n} words: {text}")
str_prompt.invoke({"n": 5, "text": "..."})   # -> StringPromptValue(text="Summarise in 5 words: ...")
```

> **Braces are the template language.** `{question}` is a variable slot. To emit a *literal* brace — e.g. example JSON inside a prompt — double it: `{{"risk": "high"}}`. A single stray `{` raises `KeyError` at invoke time, not at construction. This is the number-one prompt-template bug.

---

## LCEL: composing with the pipe

The LangChain Expression Language is one operator: `|`. It wires Runnables left-to-right so the output of one becomes the input of the next, producing a `RunnableSequence`:

```python
chain = prompt | model | parser
#        ^^^^^^   ^^^^^   ^^^^^^
#        dict     msgs    AIMessage   -> parsed value
```

```
{"question": ...}
      │
      ▼
 ┌──────────┐    ChatPromptValue   ┌───────┐    AIMessage    ┌────────┐   str
 │  prompt  │ ───────────────────► │ model │ ──────────────► │ parser │ ─────►
 └──────────┘                      └───────┘                 └────────┘
```

`a | b` is exactly `RunnableSequence(a, b)` — the operator is sugar. The composed object is *itself a Runnable*, so the whole chain has `.invoke`, `.batch`, `.stream`, and `.ainvoke`. Streaming propagates: calling `.stream()` on the sequence streams tokens out of the model through the parser transparently.

### Output parsers

The model returns an `AIMessage`. A parser turns it into the type your code actually wants.

`StrOutputParser` is the common case — it pulls `.content` out as a plain string so your chain returns `str`, not `AIMessage`:

```python
from langchain_core.output_parsers import StrOutputParser

chain = chat_prompt | model | StrOutputParser()
chain.invoke({...})   # -> "A readiness probe gates traffic until the pod is ready."
```

### Structured output

For typed results, define a Pydantic model and either call `.with_structured_output()` on the model (preferred — it uses the provider's native tool/JSON mode) or pipe through a `PydanticOutputParser`.

```python
from pydantic import BaseModel, Field

class Diagnosis(BaseModel):
    cause: str = Field(description="root cause in a few words")
    severity: int = Field(description="1 (info) to 5 (critical)")

structured_model = model.with_structured_output(Diagnosis)
chain = chat_prompt | structured_model          # note: NO parser needed
result = chain.invoke({...})                     # -> Diagnosis(cause=..., severity=...)
result.severity                                  # -> int, validated
```

`.with_structured_output(Schema)` returns a new Runnable whose output is a validated `Schema` instance. Use `PydanticOutputParser` only when your model lacks native structured-output support — it injects format instructions into the prompt and parses the text back, which is less reliable.

---

## The composition primitives

Beyond `|`, LCEL gives you a handful of Runnables for shaping data flow. These are what let a chain do more than a straight line.

### `RunnableLambda` — wrap any function

Any callable becomes a Runnable. Inside a `|` sequence a bare function is coerced automatically, but wrapping is explicit and gives you `.batch`/`.stream`/async:

```python
from langchain_core.runnables import RunnableLambda

normalise = RunnableLambda(lambda text: text.strip().lower())
chain = normalise | chat_prompt | model | StrOutputParser()
```

### `RunnableParallel` — fan out

A **dict** of Runnables runs all branches on the *same input* and collects results into a dict. The literal `{...}` is coerced to `RunnableParallel`:

```python
from langchain_core.runnables import RunnableParallel

analysis = RunnableParallel(
    summary=summary_chain,
    sentiment=sentiment_chain,
    keywords=keyword_chain,
)
analysis.invoke(doc)   # -> {"summary": ..., "sentiment": ..., "keywords": ...}
# branches execute concurrently, not one after another
```

### `RunnablePassthrough` — carry the input forward

`RunnablePassthrough()` returns its input unchanged — essential for keeping the original data alongside a computed value. `.assign()` adds keys to a dict input without dropping the existing ones:

```python
from langchain_core.runnables import RunnablePassthrough

# Classic RAG shape: keep the question, add retrieved context
chain = (
    RunnablePassthrough.assign(context=lambda x: retriever.invoke(x["question"]))
    | prompt            # prompt sees both {question} and {context}
    | model
    | StrOutputParser()
)
```

### `RunnableBranch` — conditional routing

Picks the first branch whose predicate is true, else a default — a `Runnable` if/elif/else:

```python
from langchain_core.runnables import RunnableBranch

router = RunnableBranch(
    (lambda x: x["kind"] == "code",  code_chain),
    (lambda x: x["kind"] == "prose", prose_chain),
    default_chain,                                  # fallback (no predicate)
)
```

---

## Configuring Runnables

These methods return a *new* Runnable (nothing mutates in place) with behaviour layered on.

| Method | Effect |
|--------|--------|
| `.bind(**kwargs)` | freeze call-time arguments, e.g. `model.bind(stop=["\n\n"], temperature=0)` |
| `.with_config(...)` | attach config — `run_name`, `tags`, `max_concurrency` for batch |
| `.with_retry(...)` | retry on exception with exponential backoff |
| `.with_fallbacks([...])` | on failure, try alternative Runnables in order |

```python
robust_model = (
    model.bind(temperature=0)
         .with_retry(stop_after_attempt=3)
         .with_fallbacks([backup_model])     # if primary fails all retries
)
chain = prompt | robust_model | StrOutputParser()
```

`.bind()` is how you pin per-call model knobs *inside* a chain, where `.invoke()` only accepts the chain's input and has nowhere to pass `temperature`. `.with_retry()` and `.with_fallbacks()` turn transient provider errors (429s, timeouts) and hard outages into recoverable paths — without a single `try/except` in your business logic.

---

## Streaming, batching, async — for free

Because the composed chain is a Runnable, you get all three execution modes without extra code:

```python
# token streaming — yields partial strings as the model generates
for chunk in chain.stream({"question": "Explain pod disruption budgets"}):
    print(chunk, end="", flush=True)

# batch — many inputs, parallelised (bounded by max_concurrency)
chain.batch([{"question": q} for q in questions],
            config={"max_concurrency": 5})

# async — in a FastAPI handler / asyncio context
answer = await chain.ainvoke({"question": "..."})
async for chunk in chain.astream({"question": "..."}):
    ...
```

Streaming works end-to-end: tokens flow out of the model, through `StrOutputParser` (which passes chunks straight through), to your loop. A `RunnableLambda` wrapping a non-streaming function simply yields its whole result as one chunk — the contract still holds, you just don't get incremental output from that step.

---

## Testing LCEL with no API key, no network

This is the part that makes the course's challenges work, so internalise it: **you can build and unit-test a complete chain against a fake chat model that returns scripted responses — deterministically, offline, in milliseconds.** The fakes live in `langchain_core` and are full Runnables, so they drop into a chain exactly where a real model would.

```python
from langchain_core.language_models.fake_chat_models import FakeListChatModel
from langchain_core.language_models.fake import FakeListLLM

# chat model: returns these contents in order, one per .invoke()
fake_chat = FakeListChatModel(responses=["four", "five", "six"])
fake_chat.invoke("anything")          # -> AIMessage(content="four")
fake_chat.invoke("anything")          # -> AIMessage(content="five")  (advances)

# text LLM equivalent (string in, string out)
fake_llm = FakeListLLM(responses=["hello"])
fake_llm.invoke("anything")           # -> "hello"
```

`FakeListChatModel` cycles through `responses` on successive calls — index `n % len(responses)` — so the output is fully determined by call order, never by sampling. A full chain test:

```python
from langchain_core.prompts import ChatPromptTemplate
from langchain_core.output_parsers import StrOutputParser
from langchain_core.language_models.fake_chat_models import FakeListChatModel

def build_chain(model):
    prompt = ChatPromptTemplate.from_messages([
        ("system", "You are a {persona}."),
        ("human", "{question}"),
    ])
    return prompt | model | StrOutputParser()

def test_chain_shape_and_wiring():
    fake = FakeListChatModel(responses=["A readiness probe gates traffic."])
    chain = build_chain(fake)
    out = chain.invoke({"persona": "SRE", "question": "readiness probe?"})
    assert out == "A readiness probe gates traffic."   # StrOutputParser unwrapped it

def test_batch_runs_every_input():
    fake = FakeListChatModel(responses=["one", "two"])
    chain = build_chain(fake)
    outs = chain.batch([
        {"persona": "SRE", "question": "q1"},
        {"persona": "SRE", "question": "q2"},
    ])
    assert outs == ["one", "two"]
```

What you are actually testing is **your wiring** — prompt variables resolve, the pipe order is right, the parser unwraps the message, branches route correctly, `.assign` carries the right keys — none of which depends on model quality. The model's *intelligence* is not under test; your *composition* is. For structured-output chains, swap in a fake whose scripted response is the JSON your parser expects. Reserve real-model calls for a handful of integration tests you run deliberately, never in the unit loop.

### A full tiny chain and its output

```python
from langchain_core.prompts import ChatPromptTemplate
from langchain_core.output_parsers import StrOutputParser
from langchain_core.runnables import RunnableParallel, RunnablePassthrough
from langchain_core.language_models.fake_chat_models import FakeListChatModel

model = FakeListChatModel(responses=["CrashLoopBackOff: the container keeps exiting."])

prompt = ChatPromptTemplate.from_messages([
    ("system", "You are a terse Kubernetes SRE."),
    ("human", "Explain: {term}"),
])

explain = prompt | model | StrOutputParser()

# fan out: keep the raw term, add the explanation beside it
chain = RunnableParallel(
    term=RunnablePassthrough(),
    explanation=(lambda x: {"term": x}) | explain,
)

print(chain.invoke("CrashLoopBackOff"))
```

```text
{'term': 'CrashLoopBackOff',
 'explanation': 'CrashLoopBackOff: the container keeps exiting.'}
```

No key, no network, same answer every run — a test you can assert on exactly.

---

## Debugging

LCEL failures are almost always **shape mismatches** at a `|` boundary: one Runnable emits a type the next did not expect. Diagnose by invoking each stage in isolation and checking the type.

| Symptom | Likely cause | Fix |
|---------|--------------|-----|
| `KeyError: 'question'` building/invoking a prompt | A `{var}` in the template has no matching key in the invoke dict; or a literal brace wasn't doubled | Double literal braces (`{{ }}`); pass every variable; `prompt.input_variables` lists what's required |
| `AttributeError: 'AIMessage' object has no attribute 'lower'` (or similar) downstream | You forgot `StrOutputParser()` — the next step got an `AIMessage`, not a `str` | Add the parser, or read `.content` in your lambda |
| Chain returns an `AIMessage` when you wanted text | No parser on the end of the sequence | Append `| StrOutputParser()` |
| `.with_structured_output` result fails validation | Model emitted JSON that doesn't match the schema; or the provider lacks native structured output | Tighten field `description`s; verify the provider supports it, else use `PydanticOutputParser` |
| Each input in `.batch()` gets the *same* fake response | `FakeListChatModel` cycles by call index — fewer `responses` than calls means it wraps around | Supply one scripted response per expected model call |
| `TypeError: expected dict, got str` mid-chain | A step upstream of a prompt emits a bare string but the prompt wants a dict | Insert a `RunnableLambda` / `RunnableParallel` to reshape into the dict the prompt expects |
| `.stream()` yields one big chunk, not tokens | A non-streaming step (plain lambda, or a fake model) sits in the path | Expected for fakes/lambdas; real streaming needs a streaming-capable model and transparent downstream steps |

Two techniques that resolve most of the above:

```python
# 1. Bisect the pipe — invoke each prefix and inspect the type at the seam
p = prompt.invoke(inputs);        print(type(p))   # ChatPromptValue?
m = (prompt | model).invoke(inputs); print(type(m))   # AIMessage?

# 2. Name and trace runs so logs/LangSmith show which step threw
chain = (prompt | model | StrOutputParser()).with_config(run_name="diagnose")
```

> **War story.** A chain that passed every unit test threw `KeyError: 'context'` the first time it hit production traffic. The tests all invoked with a dict that happened to include `context`; the prompt also referenced `{context}`, but the *retrieval step that was supposed to supply it* had been written as a plain `lambda x: retriever.invoke(x)` piped **before** the prompt — returning a list of documents, not a dict with a `context` key. The fix was `RunnablePassthrough.assign(context=...)`, which merges the computed key into the dict instead of replacing it. The lesson: a `|` seam is a type contract. When a chain breaks, don't stare at the whole thing — invoke each prefix and print the type at the boundary. The break is always where the emitted type stops matching the expected one.

---

## Checkpoint

You're ready for the challenges when you can, without looking anything up:

- Explain what makes something a `Runnable` and name the four core methods — and why implementing `.invoke()` gets you `.batch`, `.stream`, and the async variants for free.
- Build a `prompt | model | parser` chain from scratch and state what type flows across each `|` seam.
- Choose correctly between `StrOutputParser`, `.with_structured_output(Schema)`, and `PydanticOutputParser`, and justify the choice.
- Reach for the right primitive — `RunnableParallel` (fan-out), `RunnablePassthrough`/`.assign` (carry input forward), `RunnableBranch` (routing), `RunnableLambda` (wrap a function) — given a data-flow requirement.
- Harden a chain with `.bind()`, `.with_retry()`, and `.with_fallbacks()` and explain what each buys you and why `.bind()` is needed inside a sequence.
- Write a deterministic, offline unit test of a chain using `FakeListChatModel` / `FakeListLLM`, and articulate that it tests your *wiring*, not the model's intelligence.
- Diagnose a broken chain by bisecting the pipe and checking the type at each seam, and recognise the double-brace and missing-parser bugs on sight.

➡ Next up: **Messages, Memory & Chat History** — turning a stateless chain into a multi-turn conversation without re-sending the whole transcript by hand.
