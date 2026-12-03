# Performance Engineering — Learning Path & Syllabus

> **Difficulty:** Advanced  
> **Estimated time:** 16–22 h  
> **Prerequisites:** Python (challenges use a local load/profile harness), pip install pytest, Course 10 helps  
> **Topics:** performance, load-testing, profiling, latency, capacity, optimization

---

## About This Course

Make it fast and prove it: performance methodology (measure, don't guess; USE/RED), load testing (open vs closed models, think time), latency & percentiles (why p99, coordinated omission), profiling (CPU/memory hotspots, flamegraphs), concurrency & throughput (Little's Law, queueing), caching & data-path tuning, and capacity planning — each a runnable, measured, pytest-judged exercise.

---

## Modules

This course has **7 guided reading modules**. Work through them in order — each ends with a Checkpoint section to test your understanding before moving on.

### Module 01: Performance Methodology

> **Module 01 · Course 29** — Before you write a single benchmark, you need a framework that stops you optimizing the wrong thing. This module is that framework. Speed without measurement is guesswork; measurement without a model is noise.

### Module 02: Load Testing

> **Module 02 · Course 29** — Knowing what to measure is half the battle; generating the load correctly is the other half. Most "performance tests" that reach production are measuring the wrong thing because the load model is wrong. This module fixes that.

### Module 03: Latency & Percentiles

> **Module 03 · Course 29** — "Average response time is 50 ms" is one of the most dangerous sentences in systems engineering. It conceals the distribution, hides the tail, and misleads capacity planning. This module replaces the average with the mental model you actually need.

### Module 04: Profiling

> **Module 04 · Course 29** — A profile is a map. Before you change a line of performance-critical code, you need a map that tells you where the time is actually spent. Without one, you're navigating by feel — and the first thing every experienced engineer will ask when you claim a speedup is "did you profile first?"

### Module 05: Concurrency & Throughput

> **Module 05 · Course 29** — Most services fall over not because a single request is slow, but because too many hit at once and the system backs up. This module gives you the physics of that backup: Little's Law, queueing theory, and the Universal Scalability Law. Once you can see saturation coming in the math, you can size worker pools correctly and design backpressure instead of discovering it during an incident.

### Module 06: Caching & Data-Path Tuning

> **Module 06 · Course 29** — The fastest work is the work you never do. This module is about the full stack of places you can skip work: CPU caches, in-process memoization, write batching, zero-copy IO, N+1 elimination, and data-layout-driven locality. None of it requires heroics; most of it is reading a flame graph and asking "did I have to allocate that?"

### Module 07: Capacity Planning & Cost

> **Module 07 · Course 29** — "We need more servers" is not a capacity plan. A capacity plan is a number: how many instances, what size, at what utilization target, to meet what SLO, at what cost per request. This module walks from load-test data to a defensible instance count, explains why the latency knee makes naive CPU-headroom math dangerous, and shows you how HPA targets translate to actual fleet size under traffic spikes.

---

## Challenges

This course has **6 hands-on challenges**. Each challenge plants a scenario in your terminal; you investigate and capture the flag.

| # | Challenge | Difficulty | Type | Est. | Points |
|---|-----------|-----------|------|------|--------|
| 1 | Optimize the Hotspot | Medium | verifier | 30 min | 20 pts |
| 2 | Measure Percentiles | Medium | verifier | 30 min | 20 pts |
| 3 | Cache to Hit SLO | Hard | verifier | 45 min | 25 pts |
| 4 | Build a Load Harness | Hard | verifier | 45 min | 25 pts |
| 5 | Size the Pool | Hard | verifier | 40 min | 25 pts |
| 6 | Capacity Estimate | Medium | verifier | 30 min | 20 pts |

### Challenge Objectives

**1. Optimize the Hotspot:** Replace an O(n²) log-intersection function with an O(n) implementation — verified by a complexity proxy that catches any nested-loop solution.
**2. Measure Percentiles:** Implement correct p50/p95/p99 percentile computation with linear interpolation and an SLO-breach detector — verified against known reference values including edge cases.
**3. Cache to Hit SLO:** Add an unbounded cache and an LRU-bounded cache to a request processor so the expensive-compute call count stays below the target — verified by measuring actual calls, not timing.
**4. Build a Load Harness:** Implement a concurrent load harness — open model, per-request latency collection, throughput + p95 reporting, concurrency cap enforced.
**5. Size the Pool:** Apply Little's Law to compute the minimum worker-pool size that sustains a throughput target without the queue growing unbounded.
**6. Capacity Estimate:** Given a QPS target, per-request service time, and SLO headroom, compute required instance count and max sustainable QPS using the standard capacity formula.

---

## Suggested Learning Order

```
Module 1: Performance Methodology
  ↓
Module 2: Load Testing
  ↓
Module 3: Latency & Percentiles
  ↓
Module 4: Profiling
  ↓
Module 5: Concurrency & Throughput
  ↓
Module 6: Caching & Data-Path Tuning
  ↓
Module 7: Capacity Planning & Cost
  ↓
Challenge 1: Optimize the Hotspot
  ↓
Challenge 2: Measure Percentiles
  ↓
Challenge 3: Cache to Hit SLO
  ↓
Challenge 4: Build a Load Harness
  ↓
Challenge 5: Size the Pool
  ↓
Challenge 6: Capacity Estimate
```

> **Track your progress** using the platform — solved challenges show a checkmark on the course page, and each module page shows "Module X of Y" so you always know where you are.
