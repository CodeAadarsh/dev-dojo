# Generative AI: RAG & Applied AI — Learning Path & Syllabus

> **Difficulty:** Intermediate → Advanced  
> **Estimated time:** 18–24 h  
> **Prerequisites:** Python basics, Local LLM via Ollama (Mac Mini) or an API key, Backend basics help  
> **Topics:** genai, llm, rag, embeddings, agents, evaluation, applied-ai

---

## About This Course

Applied generative AI end to end: LLM fundamentals & prompting, embeddings & vector search, retrieval-augmented generation (chunking, retrieval, reranking), tool-using agents, evaluation & guardrails, cost/latency engineering, and serving a RAG app — runnable locally with Ollama and deployable to Kubernetes.

---

## Modules

This course has **6 guided reading modules**. Work through them in order — each ends with a Checkpoint section to test your understanding before moving on.

### Module 01: LLM Fundamentals & Prompting

> **Module 01 · Course 11** — The model is not a database that retrieves facts and not a search engine that scores documents. It is a function that maps a token sequence to a probability distribution over the next token — sampled according to knobs you control. Once that model is in your head, every production failure mode becomes predictable rather than mysterious.

### Module 02: Embeddings & Vector Search

> **Module 02 · Course 11** — Text is discrete; meaning is continuous. An embedding model maps text into a point in high-dimensional space such that semantically similar texts land near each other. Once you understand that geometry, vector search is just "find the nearest points," and every failure mode — wrong results, slow queries, index drift — becomes a geometry problem you can reason about.

### Module 03: Retrieval-Augmented Generation

> **Module 03 · Course 11** — A language model's knowledge is frozen at training time. RAG unfreezes it: instead of asking the model to remember, you retrieve the relevant facts at query time and inject them into the context. The model's job is then synthesis — not memory. That distinction determines every architectural decision in this module, and every failure mode.

### Module 04: Agents & Tool Use

> **Module 04 · Course 11** — A single prompt with a perfect system message will outperform a twelve-step agent on most tasks. Know when the overhead is worth it, then build agents that don't eat themselves.

### Module 05: Evaluation & Guardrails

> **Module 05 · Course 11** — Shipping an LLM feature without an eval harness is like deploying without tests and calling it CI. This module builds the measurement layer that tells you whether your RAG pipeline, agent, or generation endpoint is actually improving — and the guardrails that keep it from doing harm.

### Module 06: Serving & Cost Engineering

> **Module 06 · Course 11** — A RAG pipeline that's correct but costs $4,000/month and p99-latencies your users into churning is not production-ready. This module is about the arithmetic and systems design that make LLM features economically viable.

---

## Challenges

This course has **6 hands-on challenges**. Each challenge plants a scenario in your terminal; you investigate and capture the flag.

| # | Challenge | Difficulty | Type | Est. | Points |
|---|-----------|-----------|------|------|--------|
| 1 | Structured Output | Medium | verifier | 30 min | 20 pts |
| 2 | Embeddings Search | Medium | verifier | 35 min | 20 pts |
| 3 | RAG Citation | Hard | discovery | 45 min | 25 pts |
| 4 | Tool-Using Agent | Hard | verifier | 40 min | 25 pts |
| 5 | Retrieval Evaluation | Hard | verifier | 45 min | 25 pts |
| 6 | Serve RAG on Kubernetes | Hard | verifier | 50 min | 30 pts |

### Challenge Objectives

**1. Structured Output:** Implement a parser that coerces raw LLM output into a validated incident-report schema — the foundational skill behind any reliable AI pipeline.
**2. Embeddings Search:** Implement cosine-similarity top-k retrieval over a precomputed embedding corpus — no LLM required, pure vector math.
**3. RAG Citation:** Build a chunk-and-retrieve pipeline over a real knowledge base and surface the exact passage — and the flag inside it — by answering a specific question correctly.
**4. Tool-Using Agent:** Implement a function-calling agent loop that drives a mock LLM through two tool calls and returns the correct deterministic answer.
**5. Retrieval Evaluation:** Implement a vector retriever and validate it against a labeled eval set, achieving recall@3 >= 0.80 on a deterministic benchmark.
**6. Serve RAG on Kubernetes:** Package a minimal RAG HTTP service into a Docker image, load it into a kind cluster, and deploy it as a Kubernetes Deployment in namespace dojo-genai.

---

## Suggested Learning Order

```
Module 1: LLM Fundamentals & Prompting
  ↓
Module 2: Embeddings & Vector Search
  ↓
Module 3: Retrieval-Augmented Generation
  ↓
Module 4: Agents & Tool Use
  ↓
Module 5: Evaluation & Guardrails
  ↓
Module 6: Serving & Cost Engineering
  ↓
Challenge 1: Structured Output
  ↓
Challenge 2: Embeddings Search
  ↓
Challenge 3: RAG Citation
  ↓
Challenge 4: Tool-Using Agent
  ↓
Challenge 5: Retrieval Evaluation
  ↓
Challenge 6: Serve RAG on Kubernetes
```

> **Track your progress** using the platform — solved challenges show a checkmark on the course page, and each module page shows "Module X of Y" so you always know where you are.
