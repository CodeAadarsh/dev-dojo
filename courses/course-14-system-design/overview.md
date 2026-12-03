# System Design: SDE-2 → SDE-3 — Learning Path & Syllabus

> **Difficulty:** Advanced  
> **Estimated time:** 18–24 h  
> **Prerequisites:** Backend basics (Course 10 helps), HTTP, databases & caching familiarity  
> **Topics:** system-design, scalability, distributed-systems, interviews, architecture

---

## About This Course

Design systems that scale and defend them in an interview: the requirements → estimate → API → data → deep-dive framework, load balancing / caching / CDN, replication & sharding, consistency & CAP, async messaging & backpressure, reliability & SLOs, and worked designs (URL shortener, news feed, chat, rate limiter, payment ledger).

---

## Modules

This course has **6 guided reading modules**. Work through them in order — each ends with a Checkpoint section to test your understanding before moving on.

### Module 01: The System Design Framework

> **Module 01 · Course 14** — System design is the one interview where preparation compounds faster than any other. The 6-step framework below is a forcing function, not a recipe. Use it to drive the conversation, not to fill slides.

### Module 02: Scaling Fundamentals

> **Module 02 · Course 14** — "Just scale out" is not a strategy. This module is the mechanics behind that phrase: what horizontal scaling actually requires, where it breaks, and how caching layers interact in ways that surprise engineers who've only ever deployed to a single box.

### Module 03: Data at Scale

> **Module 03 · Course 14** — You will be asked "what database would you use?" in every system design interview. The correct answer is never "Postgres" or "Cassandra" — it is always the access pattern, followed by the storage type that serves it. This module gives you the map from pattern to technology and the failure modes that live in between.

### Module 04: Async, Messaging & Backpressure

> **Module 04 · Course 14** — Synchronous request-response is comfortable but fragile: it chains availability, couples latency, and makes retries the caller's problem. Async messaging decouples those concerns — and introduces a new set of failure modes that are harder to reason about than a 500 status code. This module covers the primitives, the guarantees, and the production patterns that stop async systems from quietly losing data.

### Module 05: Reliability & Observability

> **Module 05 · Course 14** — An unreliable system is not a fast system with occasional downtime — it's a system whose users have learned not to trust it. Reliability is a design property, not an ops afterthought. This module covers the contracts (SLOs, error budgets), the load-control primitives (rate limiting, circuit breakers, bulkheads), the failure modes that kill distributed systems (retry storms, cascading failure), and the measurement model (golden signals) that tells you something is wrong before your SLA is breached.

### Module 06: Worked Designs

> **Module 06 · Course 14** — All the framework in modules 01–05 exists to be *applied*. This module walks five canonical system design problems end to end, using the same thought process you run in an interview: clarify requirements, back-of-envelope estimates, API design, data model, read/write path, deep dives, and the failure modes that interviewers probe for. Each design is self-contained and cross-references the relevant concepts from earlier modules.

---

## Challenges

This course has **16 hands-on challenges**. Each challenge plants a scenario in your terminal; you investigate and capture the flag.

| # | Challenge | Difficulty | Type | Est. | Points |
|---|-----------|-----------|------|------|--------|
| 1 | Capacity Estimation: 100M-DAU Social Feed | Medium | verifier | 30 min | 20 pts |
| 2 | Design a URL Shortener | Medium | verifier | 45 min | 20 pts |
| 3 | Choose the Datastore | Medium | discovery | 25 min | 20 pts |
| 4 | Pick the Right Rate-Limiting Algorithm | Hard | discovery | 30 min | 25 pts |
| 5 | Strong vs. Eventual: Pick the Right Consistency Model | Hard | discovery | 30 min | 25 pts |
| 6 | Spot the Bottleneck | Hard | verifier | 35 min | 25 pts |
| 7 | Idempotent Message Consumer | Medium | verifier | 40 min | 30 pts |
| 8 | Circuit Breaker State Machine | Medium | verifier | 45 min | 35 pts |
| 9 | Design a Payment Ledger (Razorpay/PhonePe-style) | Hard | verifier | 75 min | 35 pts |
| 10 | Design a Log Store (Grafana Loki-style) | Hard | verifier | 75 min | 35 pts |
| 11 | Design a Real-Time Ride Dispatch System (Uber-style) | Insane | verifier | 90 min | 50 pts |
| 12 | Design a Social News Feed | Hard | verifier | 70 min | 35 pts |
| 13 | Design a Chat System (WhatsApp-style) | Hard | verifier | 70 min | 35 pts |
| 14 | Design a Time-Series Metrics Store (Prometheus/Mimir-style) | Hard | verifier | 75 min | 35 pts |
| 14 | Design a Distributed Rate Limiter | Hard | verifier | 75 min | 35 pts |
| 15 | Design a Usage Metering and Billing Pipeline | Hard | verifier | 75 min | 35 pts |

### Challenge Objectives

**1. Capacity Estimation: 100M-DAU Social Feed:** Given a concrete spec (100M DAU, 10 posts/user/day, 1KB each), compute writes/sec, storage/year, and write bandwidth within 10% tolerance — without guessing.
**2. Design a URL Shortener:** Write a complete system-design document for a URL shortener covering Requirements, Capacity, API, Data Model, and Scaling — with a sound short-code ID scheme.
**3. Choose the Datastore:** Reason through three concrete data-access scenarios and identify the correct datastore for the target scenario — the right answer holds the flag.
**4. Pick the Right Rate-Limiting Algorithm:** Given three hard constraints — distributed, burst-tolerant, O(1) memory — identify the single algorithm that satisfies all of them and explain why every alternative fails on at least one.
**5. Strong vs. Eventual: Pick the Right Consistency Model:** Given two real services with opposite consistency requirements, identify the correct CAP choice for each and articulate the consequence of getting it wrong.
**6. Spot the Bottleneck:** Read a real-world architecture diagram, identify the single component causing P99 latency to degrade 110× under load, name the correct fix, and document your findings so the verifier can confirm them.
**7. Idempotent Message Consumer:** Implement an idempotent message consumer that stores a processed-messages key atomically with its side effect inside the same SQLite transaction, so duplicate deliveries produce no duplicate side effects.
**8. Circuit Breaker State Machine:** Implement a circuit breaker with correct CLOSED → OPEN → HALF-OPEN → CLOSED state transitions, failure threshold counting, and probe-based recovery.
**9. Design a Payment Ledger (Razorpay/PhonePe-style):** Design a double-entry payment ledger that handles idempotent payment capture, exactly-once debits in INR paise, UPI webhook fan-out, dual-write atomicity, and a reconciliation path that guarantees no money is lost.
**10. Design a Log Store (Grafana Loki-style):** Design a Loki-style log storage system: label-based index, chunk storage on object store, the cardinality problem, the query fan-out path, and multi-tier retention — for a 100 GB+/day ingestion pipeline.
**11. Design a Real-Time Ride Dispatch System (Uber-style):** Design a real-time ride dispatch system: geospatial indexing with S2/H3/geohash, the supply-demand matching loop, surge pricing triggers, driver state consistency across N nodes, and hotspot handling during demand spikes.
**12. Design a Social News Feed:** Design a social news feed that handles fan-out-on-write vs fan-out-on-read, the celebrity problem, feed ranking, and cursor-based pagination — explaining when each fanout strategy breaks down.
**13. Design a Chat System (WhatsApp-style):** Design a WhatsApp-style chat system covering delivery guarantees, server-assigned message ordering via sequence IDs, online presence, fan-out to group chats, read receipts, and connection management at scale.
**14. Design a Time-Series Metrics Store (Prometheus/Mimir-style):** Design a Prometheus-compatible time-series database: the data model, Gorilla delta-of-delta + XOR compression, the ingest path, downsampling, the query engine, and cardinality limits.
**14. Design a Distributed Rate Limiter:** Design a rate limiter that works correctly across N stateless API pods — covering algorithm selection at scale, Redis-based coordination, the local-cache layer trade-off, clock skew impact on window accuracy, and what the system does when Redis is unavailable.
**15. Design a Usage Metering and Billing Pipeline:** Design a usage-metering pipeline that handles event ingestion at scale, exactly-once aggregation, late events with watermarks, the billing correctness problem, and idempotent hourly roll-ups.

---

## Suggested Learning Order

```
Module 1: The System Design Framework
  ↓
Module 2: Scaling Fundamentals
  ↓
Module 3: Data at Scale
  ↓
Module 4: Async, Messaging & Backpressure
  ↓
Module 5: Reliability & Observability
  ↓
Module 6: Worked Designs
  ↓
Challenge 1: Capacity Estimation: 100M-DAU Social Feed
  ↓
Challenge 2: Design a URL Shortener
  ↓
Challenge 3: Choose the Datastore
  ↓
Challenge 4: Pick the Right Rate-Limiting Algorithm
  ↓
Challenge 5: Strong vs. Eventual: Pick the Right Consistency Model
  ↓
Challenge 6: Spot the Bottleneck
  ↓
Challenge 7: Idempotent Message Consumer
  ↓
Challenge 8: Circuit Breaker State Machine
  ↓
Challenge 9: Design a Payment Ledger (Razorpay/PhonePe-style)
  ↓
Challenge 10: Design a Log Store (Grafana Loki-style)
  ↓
Challenge 11: Design a Real-Time Ride Dispatch System (Uber-style)
  ↓
Challenge 12: Design a Social News Feed
  ↓
Challenge 13: Design a Chat System (WhatsApp-style)
  ↓
Challenge 14: Design a Time-Series Metrics Store (Prometheus/Mimir-style)
  ↓
Challenge 14: Design a Distributed Rate Limiter
  ↓
Challenge 15: Design a Usage Metering and Billing Pipeline
```

> **Track your progress** using the platform — solved challenges show a checkmark on the course page, and each module page shows "Module X of Y" so you always know where you are.
