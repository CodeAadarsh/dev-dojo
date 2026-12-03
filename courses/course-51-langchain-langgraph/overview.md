# Building with LangChain & LangGraph — Learning Path & Syllabus

> **Difficulty:** Intermediate → Advanced  
> **Estimated time:** 16–22 h  
> **Prerequisites:** Course 11 (GenAI) recommended, Python 3.10+; pip install langchain-core langgraph pytest, No API key needed — every challenge uses deterministic fake models  
> **Topics:** langchain, langgraph, llm, agents, rag, lcel, state-machines, human-in-the-loop

---

## About This Course

Build real LLM applications with the LangChain ecosystem, end to end: LangChain core (chat models, prompts, output parsers) composed with LCEL Runnables; retrieval-augmented generation with vector retrievers and grounded citations; tool calling and tool-dispatch agents; then LangGraph for stateful, cyclic agent systems — StateGraph with typed state and reducers, conditional-edge routing, checkpointer-backed persistence and threads, human-in-the-loop interrupts, and multi-agent orchestration — plus tracing and evaluation with LangSmith. Every challenge runs locally and is pytest-judged against fake, deterministic models, so there are no API keys, no network calls, and no flaky tests.

---

## Modules

This course has **6 guided reading modules**. Work through them in order — each ends with a Checkpoint section to test your understanding before moving on.

### Module 01: LangChain Core & LCEL

> **Module 01 · Course 51** — LangChain is not a model. It is a composition layer: a small set of protocols that let a prompt, a model, and a parser snap together into one object you can `.invoke()`, `.stream()`, `.batch()`, and `.ainvoke()` without writing any of that plumbing yourself. Learn the `Runnable` protocol and the `|` operator and the rest of the framework stops being magic.

### Module 02: Retrieval & RAG with LangChain

> **Module 02 · Course 51** — You already know what RAG *is* from course 11. This module is about the LangChain machinery that makes it composable: `Document`, the `Embeddings` interface, vector stores, the `Retriever` abstraction, and how LCEL wires all of it into one `Runnable` you can `.invoke()`, stream, and — crucially — unit-test with zero network calls.

### Module 03: Tools, Agents & Memory

> **Module 03 · Course 51** — A chat model that can only emit text is a pen pal. Give it tools, a loop to run them, and a memory to carry the conversation, and it becomes an agent that *does* things. This module builds that agent by hand so you understand every message that crosses the wire.

### Module 04: LangGraph Fundamentals

> **Module 04 · Course 51** — LCEL gave you a DAG: data flows one way, edges never loop back, the graph runs to completion in a single pass. But an agent that reasons, acts, observes, and *reasons again* is not a DAG — it is a cyclic state machine. LangGraph is the engine for exactly that: shared mutable state threaded through nodes, edges that can point backward, and a router that decides each step whether to loop or halt.

### Module 05: LangGraph in Production: Persistence & Human-in-the-Loop

> **Module 05 · Course 51** — A graph that forgets everything the moment `invoke` returns is a toy. Production agents run for minutes or hours, survive process restarts, pause to ask a human for approval, and resume exactly where they left off. The feature that unlocks all of this is one argument to `compile`: a checkpointer. This module turns your stateless `StateGraph` into a durable, resumable, interruptible system.

### Module 06: Multi-Agent Systems, Tracing & Evaluation

> **Module 06 · Course 51** — One agent with twelve tools is a junk drawer: the model routes badly, the context balloons, and every run touches code it has no business touching. Splitting that into a coordinator plus focused workers fixes the routing — and immediately makes the system impossible to debug by reading logs. This module covers both halves: the multi-agent topologies LangGraph gives you, and the LangSmith tracing and evaluation you need to keep them honest.

---

## Challenges

This course has **6 hands-on challenges**. Each challenge plants a scenario in your terminal; you investigate and capture the flag.

| # | Challenge | Difficulty | Type | Est. | Points |
|---|-----------|-----------|------|------|--------|
| 1 | Compose a Chain with LCEL | Easy | verifier | 25 min | 20 pts |
| 2 | Ground Answers with a RAG Chain | Medium | verifier | 35 min | 25 pts |
| 3 | Drive a Tool-Calling Agent Loop | Medium | verifier | 40 min | 30 pts |
| 4 | Route with a LangGraph StateGraph | Medium | verifier | 40 min | 30 pts |
| 5 | Persist State with a Checkpointer | Hard | verifier | 40 min | 30 pts |
| 6 | Pause for Approval with interrupt() | Hard | verifier | 45 min | 35 pts |

### Challenge Objectives

**1. Compose a Chain with LCEL:** Build prompt → model → parser → post-process chains with the LCEL pipe, plus a parallel fan-out, using a deterministic fake chat model.
**2. Ground Answers with a RAG Chain:** Format retrieved documents into a numbered, source-tagged context block and wire a retriever into an LCEL RAG chain that injects that context into the prompt.
**3. Drive a Tool-Calling Agent Loop:** Implement the agent loop: invoke the model, dispatch its tool_calls to tools, feed ToolMessage results back, and enforce a step budget — using scripted tool-calling messages.
**4. Route with a LangGraph StateGraph:** Build a StateGraph with a classify node, a conditional edge that routes to exactly one of two responder nodes, and an append-reducer trail that proves which path ran.
**5. Persist State with a Checkpointer:** Compile a graph with a MemorySaver checkpointer and use thread_id so state accumulates across invocations on one thread and stays isolated between threads.
**6. Pause for Approval with interrupt():** Build a graph whose review node calls interrupt() to pause for a human decision, then resumes with Command(resume=...) to approve or reject — the durable human-in-the-loop pattern.

---

## Suggested Learning Order

```
Module 1: LangChain Core & LCEL
  ↓
Module 2: Retrieval & RAG with LangChain
  ↓
Module 3: Tools, Agents & Memory
  ↓
Module 4: LangGraph Fundamentals
  ↓
Module 5: LangGraph in Production: Persistence & Human-in-the-Loop
  ↓
Module 6: Multi-Agent Systems, Tracing & Evaluation
  ↓
Challenge 1: Compose a Chain with LCEL
  ↓
Challenge 2: Ground Answers with a RAG Chain
  ↓
Challenge 3: Drive a Tool-Calling Agent Loop
  ↓
Challenge 4: Route with a LangGraph StateGraph
  ↓
Challenge 5: Persist State with a Checkpointer
  ↓
Challenge 6: Pause for Approval with interrupt()
```

> **Track your progress** using the platform — solved challenges show a checkmark on the course page, and each module page shows "Module X of Y" so you always know where you are.
