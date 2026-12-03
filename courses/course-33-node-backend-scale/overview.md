# TypeScript/Node Backend at Scale — Learning Path & Syllabus

> **Difficulty:** Advanced  
> **Estimated time:** 18–24 h  
> **Prerequisites:** TypeScript + Node 20+, npm/pnpm, Course 10 (backend) helps; Docker + kind for deploy  
> **Topics:** typescript, nodejs, api, drizzle, queues, testing, scaling

---

## About This Course

Production Node.js in TypeScript: type-safe API design, the event loop & async patterns, data access with Drizzle/Prisma, validation with zod, background jobs & queues, streaming & backpressure, error handling & observability, testing (node:test/vitest), performance (clustering, worker threads), and packaging + deploying to Kubernetes — each a runnable, test-judged exercise.

---

## Modules

This course has **7 guided reading modules**. Work through them in order — each ends with a Checkpoint section to test your understanding before moving on.

### Module 01: Type-Safe API Design

> **Module 01 · Course 33** — TypeScript's type checker runs at compile time, then evaporates. By the time your server handles a live request, every annotation is gone. This module is about closing the gap: using a single schema to generate both compile-time types and runtime validation, so a typo in a request body gets caught at the boundary — not in a `TypeError` three call-frames deep at 2 am.

### Module 02: The Event Loop & Async Patterns

> **Module 02 · Course 33** — Node.js runs your code on a single thread. One slow synchronous operation — a 200 ms JSON transform, an unbounded loop, a naïve Fibonacci call — blocks *every* concurrent request until it finishes. You already use `async/await`. This module goes deeper: what the event loop actually does between `await`s, why a blocked loop is the hardest kind of latency to diagnose, and the async patterns that prevent it.

### Module 03: Data Access with Drizzle/Prisma

> **Module 03 · Course 33** — The database is where most Node.js services spend their latency budget. This module covers the patterns that separate "it works in dev" from "it works under 500 req/s in production": schema as code so your types match your schema without drift, migrations that don't destroy data, N+1 queries (the silent killer that adds 200 extra queries to a list endpoint), and connection pooling — because opening a new DB connection per request is how you exhaust Postgres at 50 users.

### Module 04: Background Jobs & Queues

> **Module 04 · Course 33** — HTTP is a request/response protocol. The client waits. Some work — sending a transactional email, resizing uploaded images, generating a PDF report, syncing to a third-party CRM — should not happen while a user is staring at a spinner. This module covers the architecture of reliable background job processing: durable queues, workers with bounded concurrency, retry/backoff, idempotency, and the graceful-shutdown contract your workers must satisfy before Kubernetes kills the process.

### Module 05: Streaming & Backpressure

> **Module 05 · Course 33** — Most Node services never touch streams until a customer uploads a 2 GB file and the process exits with `exit code 137`. This module covers how Node's stream machinery actually works, why backpressure is the thing that saves you, and how async iterators have quietly become the cleanest way to consume a stream in modern TypeScript.

### Module 06: Testing & Observability

> **Module 06 · Course 33** — A service that works on your laptop but catches you off guard in production is untested. A service that's failing silently and you don't know it is unobserved. These are two sides of the same problem: you don't have enough signal about what your code is actually doing. This module fixes that.

### Module 07: Performance & Scaling

> **Module 07 · Course 33** — Node is single-threaded. For I/O-bound work that's usually fine. For CPU-bound work it's a liability. For anything at scale, it's the thing you work around — with clustering, worker threads, careful connection management, and a deployment that doesn't drop requests when you roll out a fix. This module covers each.

---

## Challenges

This course has **6 hands-on challenges**. Each challenge plants a scenario in your terminal; you investigate and capture the flag.

| # | Challenge | Difficulty | Type | Est. | Points |
|---|-----------|-----------|------|------|--------|
| 1 | Type-Safe Endpoint | Medium | verifier | 30 min | 20 pts |
| 2 | Don't Block the Event Loop | Hard | verifier | 40 min | 25 pts |
| 3 | Typed Queries and N+1 Prevention | Hard | verifier | 45 min | 25 pts |
| 4 | In-Memory Queue Worker | Hard | verifier | 45 min | 25 pts |
| 5 | Stream Backpressure | Hard | verifier | 40 min | 25 pts |
| 6 | Dockerize and Deploy to Kubernetes | Hard | verifier | 60 min | 30 pts |

### Challenge Objectives

**1. Type-Safe Endpoint:** Implement a Fastify endpoint that validates the request body with Zod (returning 400 on bad input), returns 201 on create, and 404 on missing resource — with TypeScript types inferred end-to-end from the Zod schema.
**2. Don't Block the Event Loop:** Refactor a CPU-heavy handler that blocks Node's event loop so that concurrent requests remain responsive — using setImmediate-based chunking or worker_threads — without changing the returned result.
**3. Typed Queries and N+1 Prevention:** Implement typed Drizzle ORM queries: a basic filter, a LEFT JOIN that eliminates N+1 (verified by a query counter), and an atomic transaction that inserts two related records.
**4. In-Memory Queue Worker:** Implement a worker that drains an in-memory queue with bounded concurrency, exponential-backoff retries, idempotency by job id, and a dead-letter queue after max attempts.
**5. Stream Backpressure:** Implement a Transform stream pipeline that processes large data with correct backpressure, keeping peak buffered items within the highWaterMark, and propagates errors to the pipeline.
**6. Dockerize and Deploy to Kubernetes:** Build a slim multi-stage Docker image of a Node/TS API, load it into kind, and deploy a Deployment + Service with a readinessProbe to the dojo-node namespace — then pass a kubectl verifier.

---

## Suggested Learning Order

```
Module 1: Type-Safe API Design
  ↓
Module 2: The Event Loop & Async Patterns
  ↓
Module 3: Data Access with Drizzle/Prisma
  ↓
Module 4: Background Jobs & Queues
  ↓
Module 5: Streaming & Backpressure
  ↓
Module 6: Testing & Observability
  ↓
Module 7: Performance & Scaling
  ↓
Challenge 1: Type-Safe Endpoint
  ↓
Challenge 2: Don't Block the Event Loop
  ↓
Challenge 3: Typed Queries and N+1 Prevention
  ↓
Challenge 4: In-Memory Queue Worker
  ↓
Challenge 5: Stream Backpressure
  ↓
Challenge 6: Dockerize and Deploy to Kubernetes
```

> **Track your progress** using the platform — solved challenges show a checkmark on the course page, and each module page shows "Module X of Y" so you always know where you are.
