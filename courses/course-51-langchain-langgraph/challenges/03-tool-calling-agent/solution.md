# Solution — Drive a Tool-Calling Agent Loop

## The complete `run_agent()`

```python
def run_agent(
    model: BaseChatModel,
    tools: Dict[str, BaseTool],
    question: str,
    max_steps: int = 5,
) -> str:
    messages: List[BaseMessage] = [HumanMessage(content=question)]

    for _ in range(max_steps):
        ai = model.invoke(messages)
        messages.append(ai)                      # record the model's turn FIRST

        if not ai.tool_calls:                    # no tool calls => final answer
            return ai.content

        for call in ai.tool_calls:               # dispatch every requested tool
            name = call["name"]
            if name not in tools:
                raise ValueError(f"Unknown tool: {name!r}")
            result = tools[name].invoke(call["args"])
            messages.append(
                ToolMessage(content=str(result), tool_call_id=call["id"])
            )

    raise StepBudgetExceeded(
        f"Agent did not produce an answer within max_steps={max_steps}"
    )
```

## Why each piece is correct

**`messages` is the conversation and the state.**
The model is stateless; the growing `messages` list *is* the agent's memory.
Each turn appends the model's `AIMessage` and the resulting `ToolMessage`s, so
the next `model.invoke(messages)` sees the full history and can reason about
tool outputs. This is why `test_single_tool_then_answer` inspects `m.calls[1]`:
the tool result only appears on the second call if you appended it to
`messages`.

**Append the `AIMessage` before the `ToolMessage`s.**
A `ToolMessage` answers a specific tool call via `tool_call_id`. The matching
`AIMessage` (the one that *made* the call) must precede it in the list.
Reverse the order and you've built an invalid conversation — the fake model
tolerates it, but OpenAI/Anthropic return a 400.

**`tc["id"]` → `ToolMessage(tool_call_id=...)`.**
When the model requests several tools in one turn, IDs are how each result is
paired with its request. Copy the id verbatim; don't invent one.

**`tools[name].invoke(call["args"])`.**
`call["args"]` is already a dict (`{"a": 2, "b": 3}`), which is exactly what a
`BaseTool.invoke(...)` expects. The `@tool` decorator built the args schema from
the function's type hints, so LangChain validates the arguments for you.

**`for _ in range(max_steps)` + fall-through raise.**
A `while True` with a manual counter is the bug the step budget exists to
prevent. `range(max_steps)` is a hard ceiling; reaching the `raise` means the
model never stopped asking for tools.

## Trace: the two-tool chain

Query: `"add then multiply"`, `max_steps=5`

| Call | model returns | tool run | appended | `messages` len |
|------|---------------|----------|----------|----------------|
| 1 | `tool_call add(2,3)` | `add` → 5 | AIMessage, ToolMessage("5") | 3 |
| 2 | `tool_call multiply(5,4)` | `multiply` → 20 | AIMessage, ToolMessage("20") | 5 |
| 3 | `answer "Result: 20"` | — | AIMessage | 6 |

Return value: `"Result: 20"`.

## The production path

```python
from langgraph.prebuilt import create_react_agent

agent = create_react_agent(model, [add, multiply])
agent.invoke({"messages": [("user", "add then multiply")]})
```

`create_react_agent` compiles this exact loop into a LangGraph state machine —
two nodes (the model, the tool executor) and a conditional edge that routes back
to the model while `tool_calls` are present, or to `END` when they aren't. You
just hand-rolled the thing it wraps, which is why its recursion limit, message
accumulation, and tool dispatch will now look familiar.

## Apply and verify

```bash
cd ~/.kube-dojo-work/03-tool-calling-agent
# paste the solution into agent.py, then:
.venv/bin/pytest tests/ -v
bash courses/course-51-langchain-langgraph/challenges/03-tool-calling-agent/verify.sh
```
