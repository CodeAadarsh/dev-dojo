# Backend Engineering: SDE 1 → 3 — Learning Path & Syllabus

> **Difficulty:** Intermediate → Advanced  
> **Estimated time:** 20–30 h  
> **Prerequisites:** One backend language (Node/TS or Python), HTTP & SQL basics, A running kind cluster for the deploy challenges  
> **Topics:** backend, api-design, databases, caching, queues, system-design, concurrency

---

## About This Course

From SDE-1 fundamentals to SDE-3 system design: REST & gRPC API design, relational & NoSQL data modeling, indexing & transactions, caching (Redis), message queues & event-driven architecture, concurrency, idempotency & rate limiting, auth, and scaling patterns (sharding, consistency, CAP) — building and deploying real services.

---

## Modules

This course has **6 guided reading modules**. Work through them in order — each ends with a Checkpoint section to test your understanding before moving on.

### Module 01: API Design: REST, gRPC & Contracts

> **Module 01 · Course 10** — An API is a contract. The surface you design today gets called by mobile clients, partner integrations, and your own microservices for years. The decisions that look small — a 200 vs 202, a plural noun vs a verb, PUT vs PATCH — compound into either a robust, evolvable system or a minefield of breaking changes and client hacks.

### Module 02: Data Modeling & Databases

> **Module 02 · Course 10** — The query that scans 10 million rows on every page load was written in 20 seconds. The index that prevents it takes 10 minutes to reason about correctly. This module is about spending those 10 minutes.

### Module 03: Caching & Performance

> **Module 03 · Course 10** — A cache is a lie that's faster than the truth. Understanding when to tell it, how long to maintain it, and what happens when a thousand clients simultaneously discover the lie has expired is the difference between a cache that scales and one that destroys your database at exactly the worst moment.

### Module 04: Async & Messaging

> **Module 04 · Course 10** — Synchronous RPC is the wrong default for most inter-service communication. This module builds the mental model to know *when* to reach for a queue vs a stream, how Kafka actually works under the hood, and how to design consumers that are correct even when they receive the same message twice.

### Module 05: Concurrency & Reliability

> **Module 05 · Course 10** — A service that works under low load and falls over under high load isn't reliable; it's just untested. This module covers the concurrency primitives that separate thread-safe code from race conditions, and the reliability patterns — circuit breakers, bulkheads, backoff, rate limiters — that keep one misbehaving dependency from cascading into a full outage.

### Module 06: System Design (SDE-2 → SDE-3)

> **Module 06 · Course 10** — System design interviews are often treated as an art form of vague diagrams. This module treats them as engineering: specific tradeoffs with measurable consequences. The goal isn't to memorize patterns; it's to internalize the numbers and forcing functions so your design choices are derived, not recalled.

---

## Challenges

This course has **6 hands-on challenges**. Each challenge plants a scenario in your terminal; you investigate and capture the flag.

| # | Challenge | Difficulty | Type | Est. | Points |
|---|-----------|-----------|------|------|--------|
| 1 | Build a REST API | Medium | verifier | 35 min | 20 pts |
| 2 | Pagination & Status Codes | Medium | verifier | 30 min | 20 pts |
| 3 | Indexed Queries | Medium | discovery | 30 min | 20 pts |
| 4 | Token Bucket Rate Limiter | Hard | verifier | 40 min | 25 pts |
| 5 | Idempotent Endpoint | Hard | verifier | 35 min | 25 pts |
| 6 | Deploy API to kind | Hard | verifier | 45 min | 30 pts |

### Challenge Objectives

**1. Build a REST API:** Implement a complete CRUD API for an 'items' resource using FastAPI, passing a pytest harness that checks every endpoint, method, and status code.
**2. Pagination & Status Codes:** Fix a working-but-incomplete FastAPI implementation: add limit/offset pagination to the list endpoint and correct all HTTP status codes (201 on create, 404 on missing, 422 on invalid input, 204 on delete).
**3. Indexed Queries:** Use EXPLAIN QUERY PLAN to find a full-table scan in a catalog database, add the missing index on the foreign key column, and retrieve the hidden flag via the now-indexed join.
**4. Token Bucket Rate Limiter:** Implement a correct token-bucket rate limiter in Python: continuous refill, burst support, and thread-safe under concurrent requests.
**5. Idempotent Endpoint:** Add idempotency-key handling to a FastAPI orders endpoint so duplicate POSTs create exactly one order and return identical responses.
**6. Deploy API to kind:** Ship a local Flask API from docker build through kind load to a running Deployment+Service in the dojo cluster.

---

## Suggested Learning Order

```
Module 1: API Design: REST, gRPC & Contracts
  ↓
Module 2: Data Modeling & Databases
  ↓
Module 3: Caching & Performance
  ↓
Module 4: Async & Messaging
  ↓
Module 5: Concurrency & Reliability
  ↓
Module 6: System Design (SDE-2 → SDE-3)
  ↓
Challenge 1: Build a REST API
  ↓
Challenge 2: Pagination & Status Codes
  ↓
Challenge 3: Indexed Queries
  ↓
Challenge 4: Token Bucket Rate Limiter
  ↓
Challenge 5: Idempotent Endpoint
  ↓
Challenge 6: Deploy API to kind
```

> **Track your progress** using the platform — solved challenges show a checkmark on the course page, and each module page shows "Module X of Y" so you always know where you are.
