# Multi-Agent Systems, Tracing & Evaluation

> **Module 06 · Course 51** — One agent with twelve tools is a junk drawer: the model routes badly, the context balloons, and every run touches code it has no business touching. Splitting that into a coordinator plus focused workers fixes the routing — and immediately makes the system impossible to debug by reading logs. This module covers both halves: the multi-agent topologies LangGraph gives you, and the LangSmith tracing and evaluation you need to keep them honest.

You built single-agent `StateGraph` apps in modules 4–5: typed state, tool nodes, conditional edges, a checkpointer. A multi-agent system is the same machinery pointed at itself — graphs whose nodes are *other graphs*, and routing decisions made by a model instead of a fixed edge.

---

## One Agent With Tools, or Many Agents?

The first instinct when an agent gets complex is to add tools. That works until it doesn't:

| Signal you've outgrown single-agent | Why splitting helps |
|---|---|
| 8+ tools and the model picks the wrong one | Each worker sees only its own 2–3 tools; routing is a smaller decision |
| Prompt is 2k tokens of "when to use X vs Y" | Instructions move into focused per-worker system prompts |
| Naturally parallel sub-tasks (fetch 3 sources) | Workers can fan out instead of serializing |
| One context thread mixing research + writing + review | Each worker keeps its own lean context |

The cost is real — every hop is extra LLM calls and tokens. **Do not split a 3-tool agent.** Split when a single reasoning context can no longer hold the task without the model losing the thread.

---

## Topologies

Three patterns cover almost everything. They differ in *who decides where control goes next*.

### Supervisor / Router

A coordinator node inspects state and routes to one worker at a time, which returns to the coordinator. Control is always centralized.

```
            ┌──────────────┐
      ┌────▶│  supervisor  │◀────┐
      │     └──────┬───────┘     │
      │            │ routes      │ returns
      │      ┌─────┴─────┐       │
   ┌──┴───┐  ▼           ▼   ┌───┴────┐
   │result│ research   write │result  │
   └──────┘ (worker)  (worker)└───────┘
```

### Network / Handoff

Peers hand control directly to one another with `Command(goto=...)`. No central coordinator — any agent can decide the next agent.

```
   ┌─────────┐   handoff    ┌─────────┐
   │ agent_a │─────────────▶│ agent_b │
   └─────────┘              └────┬────┘
        ▲                        │ handoff
        └────────────────────────┘
```

### Hierarchical Teams

Supervisors of supervisors. A top coordinator routes to *team* subgraphs, each of which has its own internal supervisor and workers.

```
                ┌───────────────┐
                │ top supervisor│
                └───┬───────┬───┘
            ┌───────┘       └───────┐
   ┌────────▼────────┐    ┌─────────▼────────┐
   │ research team   │    │ writing team     │
   │  (supervisor +  │    │  (supervisor +   │
   │   2 workers)    │    │   2 workers)     │
   └─────────────────┘    └──────────────────┘
```

| Topology | Control | Token cost | Reach for it when |
|---|---|---|---|
| Supervisor/router | Centralized, predictable | Medium — supervisor re-runs every hop | You want one place that owns the plan and the audit trail |
| Network/handoff | Distributed, emergent | Low–medium — no coordinator tax, but loops are easy | Peers genuinely know who's next better than a coordinator would |
| Hierarchical | Centralized, nested | High — every level adds calls | The task has distinct phases each needing several specialists |

---

## Building a Supervisor in LangGraph

A supervisor is just a node that writes a routing decision into shared state, plus a conditional edge that reads it. Here is a complete, runnable skeleton with a deterministic fake "model" (no API key — the same style every challenge in this course uses).

```python
from operator import add
from typing import Annotated, Literal, TypedDict

from langgraph.graph import StateGraph, START, END


class State(TypedDict):
    task: str
    messages: Annotated[list[str], add]   # reducer: workers append
    next: str                             # supervisor's routing decision


def route(state: State) -> str:
    """Stand-in for an LLM call with structured output. Deterministic."""
    seen = " ".join(state["messages"])
    if "research:" not in seen:
        return "research"
    if "write:" not in seen:
        return "write"
    return "done"


def supervisor(state: State) -> State:
    decision = route(state)
    return {"next": decision, "messages": [f"supervisor -> {decision}"]}


def research(state: State) -> State:
    return {"messages": ["research: found 3 sources"]}


def write(state: State) -> State:
    return {"messages": ["write: drafted the answer"]}


def pick(state: State) -> Literal["research", "write", "__end__"]:
    return END if state["next"] == "done" else state["next"]


builder = StateGraph(State)
builder.add_node("supervisor", supervisor)
builder.add_node("research", research)
builder.add_node("write", write)

builder.add_edge(START, "supervisor")
builder.add_conditional_edges(
    "supervisor", pick,
    {"research": "research", "write": "write", END: END},
)
builder.add_edge("research", "supervisor")   # workers loop back
builder.add_edge("write", "supervisor")

graph = builder.compile()
print(graph.invoke({"task": "write a brief", "messages": [], "next": ""})["messages"])
```

The shape to internalize: **workers write results into shared state and edge back to the supervisor; the supervisor re-inspects and re-routes until it decides `done`.** The `add` reducer on `messages` is what lets each worker append without clobbering the others — exactly the reducer pattern from module 4, now doing double duty as the shared scratchpad.

---

## Handoffs With `Command`

In the network topology there is no supervisor to route — a node decides the next node *and* updates state in one return value. That is what `Command` is for:

```python
from langgraph.types import Command


def agent_a(state: State) -> Command[Literal["agent_b", "__end__"]]:
    result = f"a-handled({state['task']})"
    if "escalate" in state["task"]:
        return Command(
            goto="agent_b",                                   # route
            update={"messages": [f"a -> b: {result}"]},       # and update state
        )
    return Command(goto=END, update={"messages": [f"a done: {result}"]})
```

Two things make this work:

- The return annotation `Command[Literal["agent_b", "__end__"]]` tells LangGraph which nodes `agent_a` can reach, so the graph still draws and validates correctly even though there is no `add_edge`.
- `update` is applied through the same reducers as any node return — `goto` and `update` are not two separate mechanisms, they're one atomic step.

> **Critical:** when a node returns `Command(goto=...)`, do **not** also add a static `add_edge` out of it. LangGraph fires *both* — the static edge and the `goto` — and the target runs twice. Handoff nodes route exclusively through `Command`.

---

## Subgraphs as Nodes

Any compiled graph can be used as a node in a parent graph. This is the mechanism behind hierarchical teams: a team is a graph; the top coordinator treats it as a single node.

```python
research_team = (
    StateGraph(State)
    .add_node("plan", plan)
    .add_node("search", search)
    .add_edge(START, "plan")
    .add_edge("plan", "search")
    .compile()                      # a compiled graph...
)

parent = StateGraph(State)
parent.add_node("research_team", research_team)   # ...used directly as a node
parent.add_node("writer", writer)
parent.add_edge(START, "research_team")
parent.add_edge("research_team", "writer")
parent.add_edge("writer", END)
parent = parent.compile()
```

### Shared vs. separate state schemas

- **Shared schema** (above): the subgraph is built on the *same* `State` TypedDict. Parent state flows straight in and the subgraph's writes land back in the parent's channels through their reducers. Simplest; use it when the team operates on the same data.
- **Separate schema**: the subgraph has its own state shape. Then you cannot drop the compiled graph in directly — wrap it in a node function that *translates* parent state down and the result back up:

```python
def call_research_team(state: ParentState) -> ParentState:
    sub_out = research_team.invoke({"query": state["task"]})   # down-translate
    return {"messages": [sub_out["summary"]]}                   # up-translate

parent.add_node("research_team", call_research_team)
```

Separate schemas are more boilerplate but keep teams genuinely decoupled — a team can evolve its internal state without touching the parent. (A subgraph can also push to the parent with `Command(graph=Command.PARENT, goto=...)` when it needs to hand control *out* of itself.)

---

## Tracing With LangSmith

Here is the uncomfortable truth about everything above: a two-level hierarchical system can fire 20+ LLM calls for one user request, nested three deep. When it returns a wrong answer, `print` debugging is hopeless. You need the tree.

- A **trace** is one top-level invocation (one user request through the whole graph).
- A **run** (shown as a **span**) is one unit inside it — a node, a tool, an LLM call. Runs nest: a subgraph's runs are children of the parent node's run.

Enabling tracing requires **no code change** — LangChain and LangGraph auto-instrument when these env vars are set:

```bash
export LANGSMITH_TRACING=true
export LANGSMITH_API_KEY=lsv2_...
export LANGSMITH_PROJECT=multi-agent-dev   # groups traces; defaults to "default"
```

For plain Python functions that aren't LangChain objects (your own tools, a custom retriever), add the `@traceable` decorator so they show up as spans instead of black holes:

```python
from langsmith import traceable


@traceable(run_type="tool")
def web_search(query: str) -> str:
    ...
    return results
```

Reading a trace tree is the core skill. It looks like this:

```
▸ trace: run_graph                            4.8 s   12,400 tok   $0.021
  ▸ supervisor                                0.6 s      820 tok   routed -> research
  ▾ research_team (subgraph)                  3.1 s    9,100 tok
      ▸ plan                                  0.5 s      610 tok
      ▸ web_search (tool)                     1.9 s        — tok   ⚠ 2 retries
      ▸ summarize                             0.7 s    8,490 tok   ← token hog
  ▸ supervisor                                0.4 s      770 tok   routed -> write
  ▸ writer                                    0.3 s    1,900 tok
```

Three reads off one tree: the **latency** lives in `web_search` (2 retries — a flaky tool, not the model); the **token cost** is almost all in `summarize` (it's being handed the full raw search payload); and the supervisor ran twice, as expected, at ~800 tokens a hop. None of that is visible in the final answer. Nested agent calls are exactly where tracing stops being nice-to-have: the failure is three levels down, and the tree is the only thing that shows you which level.

---

## Evaluation With LangSmith

Tracing tells you what *one* run did. Evaluation tells you whether a *change* made the system better or worse across many runs — the regression discipline from your test suite, applied to a non-deterministic system.

### Datasets, evaluators, `evaluate`

A **dataset** is a set of examples, each with `inputs` and (usually) reference `outputs`:

```python
from langsmith import Client, evaluate

client = Client()
client.create_dataset("agent-qa")
client.create_examples(
    dataset_name="agent-qa",
    inputs=[{"task": "summarize the Q3 report"}],
    outputs=[{"answer": "Revenue up 12%.", "tools": ["search", "summarize"]}],
)
```

An **evaluator** is a function scoring one output against its reference. The modern signature takes `outputs` and `reference_outputs` by name:

```python
def exact_match(outputs: dict, reference_outputs: dict) -> bool:
    return outputs["answer"].strip() == reference_outputs["answer"].strip()


def judge(inputs: dict, outputs: dict, reference_outputs: dict) -> dict:
    # LLM-as-judge for free-form answers exact match can't grade
    verdict = judge_model.invoke(
        f"Question: {inputs['task']}\n"
        f"Reference: {reference_outputs['answer']}\n"
        f"Answer: {outputs['answer']}\n"
        "Score 0-1 for factual agreement. Reply with just the number."
    )
    return {"key": "judged_accuracy", "score": float(verdict.content)}
```

`evaluate` runs your target over every example and applies the evaluators:

```python
results = evaluate(
    lambda inputs: run_graph(inputs["task"]),   # target: inputs dict -> outputs dict
    data="agent-qa",
    evaluators=[exact_match, judge, trajectory_match],
    experiment_prefix="agent-v2",
)
```

### Evaluate trajectories, not just answers

For agents, the final answer is only half the story. A system that returns the right answer by calling the wrong tools in the wrong order is one prompt change away from breaking. Have your target emit the *trajectory* (the ordered tool/node sequence) and grade it:

```python
def trajectory_match(outputs: dict, reference_outputs: dict) -> bool:
    return outputs["tools"] == reference_outputs["tools"]   # right tools, right order
```

### Offline vs. online, and CI

- **Offline eval** runs against a fixed dataset — reproducible, gates your PRs.
- **Online eval** attaches evaluators to *live production traces* (e.g. an LLM-judge on a 5% sample), catching drift that your frozen dataset can't.

Wire offline eval into CI so every change to a prompt, a worker, or a routing function is scored before merge:

```python
def test_agent_no_regression():
    results = evaluate(target, data="agent-qa",
                       evaluators=[exact_match, trajectory_match])
    df = results.to_pandas()
    assert df["feedback.exact_match"].mean() >= 0.90
    assert df["feedback.trajectory_match"].mean() >= 0.85   # don't just check answers
```

Update the baseline as a deliberate, reviewed act — never auto-bump it on merge.

---

## Cost & the "Trace First, Optimize Second" Discipline

Multi-agent systems fail silently on cost before they fail on quality. Total tokens is the sum over every node, and the usual culprit is a supervisor that re-sends the full accumulated history on every hop — an N-worker task pays the supervisor's growing context N times.

The discipline is not "optimize the obvious thing." It's **trace first, optimize second.** Pull a representative trace, read the per-node token column, and find the actual hog. In the tree above, intuition says "the supervisor loops are expensive" — the trace says `summarize` is 70% of spend because it's fed raw search output. You cannot tell those apart by reasoning; you have to read the tree. Optimize the node the trace indicts, re-trace, confirm. Guessing at multi-agent cost is how you spend a week shrinking a supervisor prompt that was never the problem.

---

## Debugging

| Symptom | Likely cause | Fix |
|---|---|---|
| A handoff target node runs twice per step | Node returns `Command(goto=...)` *and* has a static `add_edge` out of it — LangGraph fires both | Remove the static edge; handoff nodes route only through `Command` |
| Supervisor loops forever, never routes to `END` | No terminal condition in the routing function, or `done` state never gets set by a worker | Give the router an explicit exhaustion/`done` branch; cap hops with a step counter in state |
| `KeyError` / lost worker results in shared state | Two workers write the same key with no reducer, so the last write clobbers the rest | Annotate the shared channel with a reducer (`Annotated[list, add]`) so appends merge |
| Subgraph runs but its output never reaches the parent | Separate state schemas with no translation node — parent channels and subgraph channels don't line up | Wrap the compiled subgraph in a node that translates state down and the result back up |
| Traces show the graph but tool calls are invisible | Custom tools aren't LangChain objects, so they aren't auto-instrumented | Decorate them with `@traceable(run_type="tool")` |
| Nothing traces at all | `LANGSMITH_TRACING` unset, or set after the process imported LangChain | Export env vars before launch; `LANGSMITH_TRACING=true`, not `=1` |
| Eval score is flat across real prompt changes | Only grading final answers; the dataset doesn't exercise the trajectory | Add a trajectory evaluator and examples that distinguish good vs. bad tool sequences |
| LLM-judge rates everything ~1.0 | Judge prompt has no failure criteria; verbosity/self-preference bias | Give the judge explicit low-score examples; use a different model family as judge |

> **War story.** A hierarchical "research then write" system started costing 3× overnight with no code change we could find. The on-call theory was that the writing team's new model was pricier, and someone nearly reverted it. One trace killed the theory in thirty seconds: the writing team's model was cheap; the blowup was the *top supervisor*, which on each of its now-five hops was re-sending the entire research transcript — tens of thousands of tokens — because a reducer change had switched the shared `messages` channel from "summary only" to "append everything." The fix was one line restoring the summarizing reducer. The lesson is the module's lesson: in multi-agent systems the expensive node is almost never the one you'd guess. Read the trace before you touch the code.

---

## Checkpoint

You're ready for the challenges when you can, without looking anything up:

1. State two concrete signals that a single-agent-with-tools design should become multi-agent, and one reason splitting is *not* free.
2. Draw the supervisor, network/handoff, and hierarchical topologies and name, for each, who decides where control goes next.
3. Write a LangGraph supervisor: a node that writes a routing decision into shared state plus the `add_conditional_edges` call and the worker edges that loop back to it.
4. Explain what `Command(goto=..., update=...)` does in one return value, and why adding a static edge out of that node is a bug.
5. Describe the difference between using a compiled subgraph as a node under a shared schema vs. a separate schema, and what the translation node does in the separate-schema case.
6. Define trace, run, and span; list the three env vars that enable LangSmith tracing with no code change; and say when you need `@traceable`.
7. Write a LangSmith evaluator that grades an agent's *trajectory* (right tools, right order), and explain why answer-only eval misses regressions.
8. Explain "trace first, optimize second" and give the per-node reason a multi-agent system's cost hog is usually not the node you'd guess.

➡ Next up: **Deployment & Durable Execution** — checkpointers, threads, and resuming long-running agent graphs across process restarts.
