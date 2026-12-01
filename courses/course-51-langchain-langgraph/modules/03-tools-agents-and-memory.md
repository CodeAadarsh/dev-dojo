# Tools, Agents & Memory

> **Module 03 · Course 51** — A chat model that can only emit text is a pen pal. Give it tools, a loop to run them, and a memory to carry the conversation, and it becomes an agent that *does* things. This module builds that agent by hand so you understand every message that crosses the wire.

You already know how to compose a chat model, a prompt, and an output parser with LCEL (Module 01) and how to ground answers in retrieved context (Module 02). Here the model stops being a pure function of its input and starts *driving a control loop*: it asks for a tool, you run it, you feed the result back, and it asks again until done.

---

## Defining tools

A tool is a Python function the model is allowed to call. In LangChain the fastest way to make one is the `@tool` decorator, which turns a plain function into a `BaseTool` by reading its **signature and docstring**.

```python
from langchain_core.tools import tool


@tool
def get_weather(city: str, units: str = "celsius") -> str:
    """Return the current weather for a city.

    Use this for any question about temperature or conditions.
    Do NOT use it for forecasts more than 24 hours out.
    """
    return f"18 degrees and clear in {city} ({units})"
```

Three things just happened, all of them load-bearing:

| Source in your code | Becomes | Why it matters |
|---------------------|---------|----------------|
| Function name `get_weather` | `tool.name` | The model emits this string to select the tool |
| Docstring | `tool.description` | The model *routes on this text* — it is the single most important field |
| Type hints `city: str, units: str` | `tool.args` schema (JSON Schema) | Tells the model what arguments to produce and validates them |

Inspect them, then invoke the tool like any `Runnable` — with a dict keyed by argument name:

```python
get_weather.name           # 'get_weather'
get_weather.description    # 'Return the current weather for a city. ...'
get_weather.args           # {'city': {'title': 'City', 'type': 'string'}, ...}
get_weather.invoke({"city": "Berlin"})   # '18 degrees and clear in Berlin (celsius)'
```

### StructuredTool for explicit control

To wrap an existing function, attach a hand-written args schema, or separate the tool's public name from its implementation, use `StructuredTool`:

```python
from langchain_core.tools import StructuredTool


def _search(query: str, top_k: int = 3) -> str:
    return f"{top_k} results for {query!r}"


search = StructuredTool.from_function(
    func=_search,
    name="web_search",
    description="Search the web for current facts. Not for arithmetic.",
)
```

Design rule, same as any API: **one responsibility per tool, and write the description for the model, not for yourself.** A vague description ("does stuff with data") is the number-one cause of the model calling the wrong tool.

---

## Tool calling

A tool definition is useless until the model knows it exists. `bind_tools` attaches the tool schemas to a chat model and returns a new runnable:

```python
model_with_tools = model.bind_tools([get_weather, search])
response = model_with_tools.invoke("What's the weather in Berlin?")
```

The model does **not** run the tool. It responds with an `AIMessage` whose `.content` is often empty and whose `.tool_calls` carries structured requests:

```python
response.tool_calls
# [
#   {
#     "name": "get_weather",
#     "args": {"city": "Berlin"},
#     "id": "call_abc123",
#     "type": "tool_call",
#   }
# ]
```

Each tool call is a plain **dict** with `name`, `args`, and `id`. You run the named function with those `args`, then report the result back using a `ToolMessage` that references the same `id` through its `tool_call_id`:

```python
from langchain_core.messages import ToolMessage

call = response.tool_calls[0]
result = get_weather.invoke(call["args"])       # run the tool yourself
tool_msg = ToolMessage(content=result, tool_call_id=call["id"])
```

That `tool_call_id` is the thread that stitches a result to its request. Get it wrong and the model sees an orphaned answer it cannot attribute to anything.

The message sequence for a single tool round looks like this:

```
HumanMessage  "What's the weather in Berlin?"
      │
      ▼ model_with_tools.invoke([...])
AIMessage     content=""  tool_calls=[{name:get_weather, args:{city:Berlin}, id:call_abc123}]
      │
      ▼ you dispatch get_weather(city="Berlin")
ToolMessage   content="18 degrees and clear..."  tool_call_id=call_abc123
      │
      ▼ model_with_tools.invoke([Human, AI, Tool])
AIMessage     content="It's 18 degrees and clear in Berlin."  tool_calls=[]   ← final
```

The model is done when it returns an `AIMessage` with an **empty `tool_calls` list** — prose, no further requests.

---

## The agent loop by hand

An agent is just that round repeated: invoke, read `tool_calls`, dispatch each, append each `ToolMessage`, re-invoke — until the model returns no tool calls. This is exactly what the **tool-calling-agent challenge** asks you to build, so get the sequence exact.

```python
from langchain_core.messages import HumanMessage

TOOLS = {t.name: t for t in [get_weather, search]}
MAX_STEPS = 6     # hard ceiling — see below


def run_agent(model_with_tools, question: str) -> str:
    messages = [HumanMessage(content=question)]

    for _ in range(MAX_STEPS):
        ai_msg = model_with_tools.invoke(messages)
        messages.append(ai_msg)                     # the request is part of history

        if not ai_msg.tool_calls:                   # no tools → final answer
            return ai_msg.content

        for call in ai_msg.tool_calls:              # dispatch every call it made
            tool = TOOLS[call["name"]]
            observation = tool.invoke(call["args"])
            messages.append(
                ToolMessage(content=str(observation), tool_call_id=call["id"])
            )
    raise RuntimeError(f"No final answer within {MAX_STEPS} steps")
```

Three invariants people get wrong on the first try:

1. **Append the `AIMessage` *before* its `ToolMessage`s.** The model's own request must precede its answers in the list, or the next invoke sees tool results with no matching call.
2. **Answer every tool call in a turn.** The model may emit two or three in one `AIMessage`. One `ToolMessage` per call `id`, all appended before you re-invoke.
3. **Keep the running list.** Each invoke sees the *entire* accumulated history. That is the working memory for this run.

### Why the step budget is non-negotiable

Every loop iteration is one model call, and the model decides whether to continue. Without a ceiling, a model that keeps "almost answering" spins forever — and each spin costs tokens on the full, growing history. The `range(MAX_STEPS)` cap and the `raise` on exhaustion turn an unbounded cost risk into a clear, catchable failure. **Never silently return the last observation on exhaustion** — the caller cannot tell "done" from "gave up."

---

## Prebuilt agents: the production path

Writing the loop by hand is how you *understand* agents; it is not how you *ship* them. LangGraph bundles exactly this loop, battle-tested, behind one call:

```python
from langgraph.prebuilt import create_react_agent

agent = create_react_agent(model, [get_weather, search])
result = agent.invoke({"messages": [HumanMessage("Weather in Berlin?")]})
print(result["messages"][-1].content)
```

Under the hood it is the same machine as a two-node graph — an `agent` (LLM) node and a `tools` node, with a conditional edge between them:

```
   ┌─ agent (LLM) ─┐  tool_calls? ──yes──▶ tools ──┐
   │               │◀──────────── results ─────────┘
   └──── no tool_calls ────▶ END
```

That conditional edge is just `if ai_msg.tool_calls`. You will build graphs like this explicitly in Module 04; for now, know that `create_react_agent` is the loop you just wrote, with persistence, streaming, and interrupts bolted on.

---

## Memory & message history

Memory, at its simplest, is the list you were already accumulating. A multi-turn conversation is an append-only `list[BaseMessage]`:

```
[SystemMessage, HumanMessage, AIMessage, HumanMessage, AIMessage, ...]
```

The chat model is stateless — it only knows what you resend. Carrying that list across turns *is* the conversation.

### RunnableWithMessageHistory

To avoid threading the list by hand, LangChain wraps a runnable so it loads and saves history per session id:

```python
from langchain_core.chat_history import InMemoryChatMessageHistory
from langchain_core.runnables.history import RunnableWithMessageHistory

_store: dict[str, InMemoryChatMessageHistory] = {}


def get_history(session_id: str) -> InMemoryChatMessageHistory:
    return _store.setdefault(session_id, InMemoryChatMessageHistory())


chat = RunnableWithMessageHistory(model, get_history)
cfg = {"configurable": {"session_id": "u1"}}
chat.invoke([HumanMessage("Hi, I'm Dana.")], config=cfg)
chat.invoke([HumanMessage("What's my name?")], config=cfg)   # recalls "Dana"
```

### Trimming and summarizing

History grows without bound; context windows do not. `trim_messages` prunes the list to a token budget while keeping a valid message structure:

```python
from langchain_core.messages import trim_messages

trimmed = trim_messages(
    messages,
    max_tokens=2000,
    strategy="last",             # keep the most recent turns
    token_counter=model,         # model estimates token cost
    include_system=True,         # never drop the system prompt
    start_on="human",            # keep the list valid for the model
)
```

When trimming would throw away context you still need, **summarize** instead: fold the oldest turns into a single `SystemMessage` ("So far: the user is Dana, debugging a payments bug...") and keep only recent turns verbatim. You trade fidelity for a bounded token cost — the classic move for long-running assistants.

### Short-term vs long-term

| Memory | Scope | Backed by | Lives for |
|--------|-------|-----------|-----------|
| **Short-term (thread)** | This conversation | The in-context message list / graph state | The session |
| **Long-term (semantic)** | Facts across sessions | A vector store, retrieved and injected (Module 02) | Permanent |

Short-term memory is *replayed*; long-term memory is *retrieved*. In LangGraph, short-term memory is not a side list at all — it is the **persisted graph state**, saved by a checkpointer and keyed by thread (Module 05). File "memory = state" now and it will click later.

---

## Testing deterministically

The whole course judges your code against fake models so tests never touch the network. But there is a trap: a plain `FakeListChatModel` returns **text only**.

```python
from langchain_core.language_models.fake_chat_models import FakeListChatModel

fake = FakeListChatModel(responses=["hello"])
fake.invoke("hi").tool_calls        # [] — ALWAYS empty, no matter the prompt
```

It can never exercise your agent loop, because it never produces `.tool_calls`. To test tool-calling deterministically you have two options.

**Option A — drive the dispatch directly.** Skip the model entirely and feed a hand-built `AIMessage` into your dispatch code. Fast, and it is the right tool for unit-testing the "run the tools, append `ToolMessage`s" half of the loop:

```python
from langchain_core.messages import AIMessage

ai = AIMessage(content="", tool_calls=[
    {"name": "get_weather", "args": {"city": "Berlin"}, "id": "c1", "type": "tool_call"},
])
# assert your dispatcher produces a ToolMessage(tool_call_id="c1")
```

**Option B — a tiny scripted chat model.** To test the *full* loop (including termination), subclass `BaseChatModel` and return pre-scripted `AIMessage`s in order:

```python
from langchain_core.language_models.chat_models import BaseChatModel
from langchain_core.messages import AIMessage, BaseMessage
from langchain_core.outputs import ChatGeneration, ChatResult


class ScriptedChatModel(BaseChatModel):
    responses: list[AIMessage]
    _i: int = 0

    def _generate(self, messages: list[BaseMessage], stop=None,
                  run_manager=None, **kwargs) -> ChatResult:
        msg = self.responses[self._i]
        self._i += 1
        return ChatResult(generations=[ChatGeneration(message=msg)])

    @property
    def _llm_type(self) -> str:
        return "scripted"


model = ScriptedChatModel(responses=[
    AIMessage(content="", tool_calls=[
        {"name": "get_weather", "args": {"city": "Berlin"}, "id": "c1", "type": "tool_call"}]),
    AIMessage(content="It's 18 and clear in Berlin."),   # no tool_calls → terminates
])
```

Note `bind_tools` on this fake is a no-op on behavior — the responses are fixed regardless of input, which is exactly what makes the test deterministic. Script one turn with a tool call, then a turn without, and you have asserted the entire loop: dispatch, `ToolMessage` wiring, and clean termination.

---

## Debugging

| Symptom | Likely cause | Fix |
|---------|--------------|-----|
| Model never calls a tool, just answers in prose | Forgot `bind_tools`, or the tool description doesn't match the question's intent | Bind the tools; rewrite the description to name the trigger explicitly |
| `KeyError` on `call["name"]` during dispatch | Your `TOOLS` map is keyed differently than `tool.name` | Build the map from `t.name`; don't hardcode keys |
| Model loops, re-requesting the same tool to `MAX_STEPS` | `ToolMessage` missing or `tool_call_id` doesn't match the call `id` | Append one `ToolMessage` per call, copying `call["id"]` verbatim into `tool_call_id` |
| `Error: messages with tool_calls must be followed by tool messages` | You re-invoked before answering every call in the turn | Answer *all* `ai_msg.tool_calls` before the next invoke |
| Agent "forgets" earlier turns | You rebuilt the message list each turn instead of appending | Keep one accumulating list (or a `RunnableWithMessageHistory` session) |
| Tests pass with text but tool path never runs | Used `FakeListChatModel`, which never emits `.tool_calls` | Use a scripted `BaseChatModel` or drive the dispatcher directly |
| `context_length_exceeded` after a long chat | Unbounded history | `trim_messages` to a token budget, or summarize old turns |

> **War story.** An agent passed every unit test and looped forever in the first integration run. The tests used `FakeListChatModel` — which returns text and *never* a tool call — so the dispatch-and-reappend code had literally never executed in CI. The "tests" asserted only that the final string came back. The fix was a ten-line scripted `BaseChatModel` that emitted one `AIMessage` with `tool_calls` then one without; it caught a swapped `tool_call_id` on the first run. The lesson: **if your fake can't produce the structure your code branches on, your test is green theatre.**

---

## Checkpoint

You're ready for the tool-calling-agent challenge when you can, without looking anything up:

1. Write a `@tool` and name the three things LangChain derives from it (`name`, `description`, `args`) and their source in your code.
2. Explain what `bind_tools` does and what it does *not* do when you then `invoke` the model.
3. Describe the exact shape of an entry in `AIMessage.tool_calls` and how `ToolMessage.tool_call_id` links a result back to its request.
4. Write the agent loop from memory, including where the `AIMessage` and `ToolMessage`s get appended and the condition that terminates it.
5. State why the loop needs a hard step ceiling and why exhaustion should raise rather than return the last observation.
6. Explain what `create_react_agent` gives you and how its two nodes map onto the loop you wrote by hand.
7. Contrast short-term (thread) and long-term (vector) memory, and say what "memory is the graph state" will mean in LangGraph.
8. Explain why `FakeListChatModel` cannot test tool calling, and describe the two deterministic alternatives.

➡ Next up: **StateGraph & Routing** — graduate from a hand-rolled loop to a typed, cyclic state machine where the edges, not a `for` loop, decide what runs next.
