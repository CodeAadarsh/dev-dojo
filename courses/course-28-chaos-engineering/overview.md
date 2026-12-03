# Chaos Engineering — Learning Path & Syllabus

> **Difficulty:** Advanced  
> **Estimated time:** 14–20 h  
> **Prerequisites:** Courses 1 & 2 (SRE), Docker + kind, Optional: Chaos Mesh for the experiment-CR challenge  
> **Topics:** chaos-engineering, resilience, sre, fault-injection, gamedays

---

## About This Course

Break your system on purpose, safely: steady-state hypotheses & blast-radius control, failure injection (pods, processes), network chaos (latency/loss/partition), resource chaos, GameDays & experiment tooling (Chaos Mesh/Litmus), and the resilience patterns chaos validates — each a hands-on experiment against a local kind cluster.

---

## Modules

This course has **7 guided reading modules**. Work through them in order — each ends with a Checkpoint section to test your understanding before moving on.

### Module 01: Chaos Engineering Principles

> **Module 01 · Course 28** — Chaos engineering is not "break things and hope for the best." It is a disciplined experimental method that builds *measurable confidence* in a system's resilience before an incident proves you were wrong. This module is the mental model; the rest of the course is the toolbox.

### Module 02: Failure Modes & the Fault Model

> **Module 02 · Course 28** — Chaos engineering without a fault taxonomy is guesswork. You need to know *what kind* of failure you're injecting before you can predict its blast radius, choose the right tool, and interpret the results. This module builds the vocabulary and the map.

### Module 03: Pod & Process Chaos

> **Module 03 · Course 28** — Pod kills and OOM events are the most frequent real-world Kubernetes faults, yet most teams have never verified their system actually handles them gracefully. This module covers what *actually happens* inside Kubernetes when a pod dies, and how to inject these faults to confirm your resilience properties hold.

### Module 04: Network Chaos

> **Module 04 · Course 28** — Network failures are not binary. Between "everything works" and "everything is down" is a large, ambiguous territory of partial failures: slow packets, dropped retries, split quorums, expired DNS TTLs. Your system can *appear* healthy while silently corrupting user experience or data. This module gives you the tools to inject and diagnose these faults.

### Module 05: Resource Chaos

> **Module 05 · Course 28** — The most common real-world chaos isn't a dramatic network partition; it's a noisy neighbor eating your CPU slice, a runaway container filling the disk, or the kubelet quietly evicting your pod under memory pressure while your metrics look green. Resource chaos is insidious because it degrades before it crashes — and degraded is harder to catch than dead.

### Module 06: GameDays & Experiment Tooling

> **Module 06 · Course 28** — Chaos engineering without a structured hypothesis is just breaking things and hoping you learn something useful. A GameDay is a planned, time-boxed experiment with a written hypothesis, a defined blast radius, an abort condition agreed before you start, and required action items that change what ships next sprint. The discipline is in the process, not the tool.

### Module 07: Building Resilience (What Chaos Validates)

> **Module 07 · Course 28** — Every chaos experiment you've run so far was testing something. This module names the things it was testing: the resilience patterns that separate systems that degrade gracefully from systems that fail completely. Timeouts, retries, circuit breakers, bulkheads, graceful degradation — each one is a bet about failure modes, and chaos is how you collect on the bet or discover it was wrong.

---

## Challenges

This course has **6 hands-on challenges**. Each challenge plants a scenario in your terminal; you investigate and capture the flag.

| # | Challenge | Difficulty | Type | Est. | Points |
|---|-----------|-----------|------|------|--------|
| 1 | Kill and Heal | Medium | verifier | 20 min | 20 pts |
| 2 | Survive a Drain | Hard | verifier | 35 min | 25 pts |
| 3 | Chaos Mesh Experiment | Hard | verifier | 40 min | 25 pts |
| 4 | Dependency Failure: Graceful Degradation | Hard | verifier | 35 min | 25 pts |
| 5 | Steady-State Hypothesis | Hard | verifier | 40 min | 25 pts |
| 6 | Automated GameDay Runner | Hard | verifier | 50 min | 30 pts |

### Challenge Objectives

**1. Kill and Heal:** Delete a pod from a 3-replica Deployment and prove the ReplicaSet controller heals the cluster back to steady state.
**2. Survive a Drain:** Add a PodDisruptionBudget, drain a worker node, and prove the Deployment stayed available throughout.
**3. Chaos Mesh Experiment:** Author a Chaos Mesh PodChaos or NetworkChaos CR targeting dojo-chaos and verify the CR is correctly structured.
**4. Dependency Failure: Graceful Degradation:** Fix a cascading readiness failure caused by a probe that calls a downstream service, then prove the app stays Ready when the backend is scaled to zero.
**5. Steady-State Hypothesis:** Implement a steady-state SLI check and a chaos experiment runner that correctly validates a hypothesis, aborts when the pre-condition fails, and detects when a fault violates the SLI threshold.
**6. Automated GameDay Runner:** Implement an automated experiment runner that records steady state, injects chaos, monitors the SLO, auto-aborts and rolls back on breach, and emits a structured report — all verifiable by a pytest harness.

---

## Suggested Learning Order

```
Module 1: Chaos Engineering Principles
  ↓
Module 2: Failure Modes & the Fault Model
  ↓
Module 3: Pod & Process Chaos
  ↓
Module 4: Network Chaos
  ↓
Module 5: Resource Chaos
  ↓
Module 6: GameDays & Experiment Tooling
  ↓
Module 7: Building Resilience (What Chaos Validates)
  ↓
Challenge 1: Kill and Heal
  ↓
Challenge 2: Survive a Drain
  ↓
Challenge 3: Chaos Mesh Experiment
  ↓
Challenge 4: Dependency Failure: Graceful Degradation
  ↓
Challenge 5: Steady-State Hypothesis
  ↓
Challenge 6: Automated GameDay Runner
```

> **Track your progress** using the platform — solved challenges show a checkmark on the course page, and each module page shows "Module X of Y" so you always know where you are.
