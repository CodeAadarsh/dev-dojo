# LLMOps & Agentic Systems — Learning Path & Syllabus

> **Difficulty:** Advanced → Insane  
> **Estimated time:** 18–24 h  
> **Prerequisites:** Course 11 (GenAI) recommended, Python; pip install pytest, Local LLM via Ollama or an API key (optional — most challenges mock the model)  
> **Topics:** llmops, llm, agents, evaluation, guardrails, serving, observability

---

## About This Course

Operating LLMs & agents in production: how LLMOps differs from MLOps (prompts, non-determinism, eval, cost), prompt & model versioning, evaluation at scale (LLM-as-judge, regression suites), guardrails & safety (structured output, PII, prompt-injection defense), agentic systems (tool routing, multi-agent, loop & cost control), serving economics (semantic caching, batching, routing/fallback), and LLM observability (token/latency/cost tracing, output drift) — deterministic and pytest-judged, with the model mocked where needed.

---

## Modules

This course has **7 guided reading modules**. Work through them in order — each ends with a Checkpoint section to test your understanding before moving on.

### Module 01: LLMOps vs MLOps

> **Module 01 · Course 27** — If you have MLOps experience, your first instinct will be to reach for the existing playbook: version data, version models, monitor for drift. Most of that discipline still applies. The parts that don't are what will catch you in production.

### Module 02: Prompt & Model Management

> **Module 02 · Course 27** — You have a prompt. Right now it probably lives somewhere bad: a string constant in a Python file, a column in a config table, a Notion doc that someone copied into a `.env`. As soon as your system has more than one prompt, more than one model, and more than one person touching them, you have a configuration management problem. This module is how to solve it before it costs you a production incident.

### Module 03: Evaluation at Scale

> **Module 03 · Course 27** — The most dangerous phase of an LLM project is right after the demo goes well. The examples were cherry-picked, the feedback was verbal, and no one has defined what "working" means in a way a machine can check. By the time you have 10,000 users, "it seemed fine in the demo" is not a baseline you can regress against.

### Module 04: Guardrails & Safety

> **Module 04 · Course 27** — An LLM system has two attack surfaces that a conventional API does not: the input can *reprogram* the model's behavior (prompt injection), and the output can be structurally invalid, harmful, or regulatory non-compliant in ways that are hard to detect from a stack trace. Guardrails are the layer that enforces contracts on both sides.

### Module 05: Agentic Systems

> **Module 05 · Course 27** — An LLM answering a single question is a calculator. An agent using that same LLM to plan, act, and adapt across multiple steps is a different class of system — with a different class of failure modes. This module builds the mental model and the engineering discipline to ship agents that do not spin forever or silently go wrong.

### Module 06: Serving & Cost Economics

> **Module 06 · Course 27** — A model that answers correctly but takes 8 seconds to respond and costs $4/request is not production-ready — it is a demo. This module covers the full stack between "an LLM API call works" and "LLM inference is fast, cheap, and reliable at production traffic."

### Module 07: Observability for LLMs

> **Module 07 · Course 27** — Every distributed system needs observability. LLMs need more of it, because the failure modes are subtle: the model doesn't crash, it just quietly gives worse answers. This module covers tracing an LLM request end-to-end, logging without leaking PII, detecting output drift before your users file tickets, and building dashboards that actually tell you when something is wrong.

---

## Challenges

This course has **6 hands-on challenges**. Each challenge plants a scenario in your terminal; you investigate and capture the flag.

| # | Challenge | Difficulty | Type | Est. | Points |
|---|-----------|-----------|------|------|--------|
| 1 | Prompt Registry | Medium | verifier | 30 min | 20 pts |
| 2 | Eval Harness | Hard | verifier | 40 min | 25 pts |
| 3 | Output Guardrails | Hard | verifier | 40 min | 25 pts |
| 4 | Prompt Injection Defense | Hard | verifier | 40 min | 30 pts |
| 5 | Tool Routing Agent | Hard | verifier | 45 min | 30 pts |
| 6 | LLM Gateway with Cache | Hard | verifier | 50 min | 30 pts |

### Challenge Objectives

**1. Prompt Registry:** Implement a versioned prompt registry: register templates, render with variables, promote a version to production, and record output provenance.
**2. Eval Harness:** Build an eval harness that runs a mock model over a golden dataset, scores outputs with a deterministic judge, aggregates to a pass/fail verdict, and surfaces per-case failures.
**3. Output Guardrails:** Implement LLM output guardrails: enforce a flat JSON schema with coercion, and redact PII (email, phone, card numbers) from free-text responses.
**4. Prompt Injection Defense:** Implement a RAG prompt builder that enforces trust boundaries — separating operator instructions from retrieved data — so injected directives embedded in documents are detected and neutralized before they reach the model.
**5. Tool Routing Agent:** Implement an agent loop that routes queries to mock tools (calculator, lookup), feeds tool results back for multi-step reasoning, and enforces a per-run step budget to prevent infinite loops.
**6. LLM Gateway with Cache:** Build an LLM gateway that wraps a mock model call with an exact-match cache and a semantic similarity cache, reducing redundant model calls, with automatic fallback to a secondary model on primary failure.

---

## Suggested Learning Order

```
Module 1: LLMOps vs MLOps
  ↓
Module 2: Prompt & Model Management
  ↓
Module 3: Evaluation at Scale
  ↓
Module 4: Guardrails & Safety
  ↓
Module 5: Agentic Systems
  ↓
Module 6: Serving & Cost Economics
  ↓
Module 7: Observability for LLMs
  ↓
Challenge 1: Prompt Registry
  ↓
Challenge 2: Eval Harness
  ↓
Challenge 3: Output Guardrails
  ↓
Challenge 4: Prompt Injection Defense
  ↓
Challenge 5: Tool Routing Agent
  ↓
Challenge 6: LLM Gateway with Cache
```

> **Track your progress** using the platform — solved challenges show a checkmark on the course page, and each module page shows "Module X of Y" so you always know where you are.
