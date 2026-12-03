# Production SRE — Learning Path & Syllabus

> **Difficulty:** Advanced  
> **Estimated time:** 10–14 h  
> **Prerequisites:** Course 1, or equivalent production K8s experience, Comfort with Deployments, probes & kubectl  
> **Topics:** sre, scaling, observability, reliability, argocd

---

## About This Course

Pure reliability engineering: resource management & QoS classes, HPA/VPA autoscaling, PodDisruptionBudgets, zero-downtime rollouts & rollbacks, probes done right, multi-environment GitOps with ArgoCD app-of-apps, SLOs, and incident-style troubleshooting drills.

---

## Modules

This course has **7 guided reading modules**. Work through them in order — each ends with a Checkpoint section to test your understanding before moving on.

### Module 01: Reliability Foundations: SLOs, Error Budgets & the Four Golden Signals

> **Module 01 · Course 02** — You already ship to Kubernetes in production. This course is about the discipline that keeps it *reliable at scale* without heroics. Before autoscaling, rollouts, or incident drills, you need a shared language for "how good is good enough." That language is SLOs, error budgets, and the golden signals. Get this wrong and every later decision — how aggressively to roll out, when to page, what to automate — is a guess.

### Module 02: Resource Management & QoS

> **Module 02 · Course 02** — You already set `requests` and `limits` at work because a linter or an admission webhook makes you. This module is about what those two numbers *actually do* once the pod is scheduled: how they pick the node, which pod the kernel kills first under memory pressure, why a pod pinned at 40% CPU can still be desperately slow, and how to size them from real metrics instead of superstition. Get this wrong and you either waste half your cluster on padding or you get paged at 3am for an `OOMKilled` that was mathematically inevitable the day you wrote the manifest.

### Module 03: Zero-Downtime Rollouts & Rollbacks

> **Module 03 · Course 02** — "Deploy" and "no downtime" are supposed to be the same sentence. In practice most teams ship a `RollingUpdate` with default knobs, a half-wired readiness probe, and no idea what `progressDeadlineSeconds` does — and then act surprised when a bad image takes the service down for ninety seconds before anyone notices. This module is the exact mechanics: the surge/unavailable arithmetic the Deployment controller runs, how readiness *gates* the whole dance, how the controller decides a rollout is "stuck," and how to get back to safety in one command. You already do rollouts at work; this is the part that separates "it usually works" from "it provably can't drop a request."

### Module 04: PodDisruptionBudgets & Safe Draining

> **Module 04 · Course 02** — Every node in your fleet will go away. The only question is whether it leaves on *your* terms or the universe's. Node upgrades, cluster-autoscaler scale-downs, kernel patches, and spot reclaims are all **voluntary** disruptions — planned, throttleable, survivable. A kernel panic at 3am is **involuntary** — you don't get a vote. This module is about the machinery that separates the two: `PodDisruptionBudget`, `cordon`/`drain`, and the pod termination lifecycle that decides whether an in-flight request gets finished or dropped on the floor.

### Module 05: Autoscaling: HPA, VPA & Cluster Autoscaler

> **Module 05 · Course 02** — There are exactly three axes along which Kubernetes can grow to meet demand, and a different controller owns each one. The **HPA** adds *more pods*. The **VPA** makes *each pod bigger*. The **Cluster Autoscaler** adds *more nodes* when the first two run out of room to place what they asked for. Confuse them — or wire two of them to fight over the same signal — and you get thrashing, stuck `<unknown>` metrics, and pods that scale up into a cluster with nowhere to put them. This module makes the three axes and their interactions concrete.

### Module 06: SLIs, SLOs, Error Budgets & Alerting

> **Module 06 · Course 02** — Module 01 gave you the *vocabulary* of reliability: what an SLI, SLO, and error budget are, and why you alert on burn rate instead of a static threshold. This module is where that vocabulary becomes YAML, PromQL, and a dashboard you'd actually page off of. We go from "99.9% is the target" to the exact recording rules, the Alertmanager routing tree, and the Grafana panels that turn an abstract objective into something your on-call can defend at 3am.

### Module 07: Incident Response & Production Debugging

> **Module 07 · Course 02** — The burn-rate alert from Module 06 just paged you. Something is on fire, a dashboard is red, and the clock on your error budget is running. This module is the muscle memory for the next ninety seconds and the next ninety minutes: a repeatable triage loop you can run while adrenaline is degrading your judgement, the tools that let you debug a container you can't even get a shell into, the instinct that saves the most time (roll back first, understand later), and the blameless postmortem that stops you having the same incident twice.

---

## Challenges

This course has **7 hands-on challenges**. Each challenge plants a scenario in your terminal; you investigate and capture the flag.

| # | Challenge | Difficulty | Type | Est. | Points |
|---|-----------|-----------|------|------|--------|
| 1 | Autoscale Under Load | Medium | verifier | 25 min | 25 pts |
| 2 | Zero-Downtime Rollout | Medium | verifier | 20 min | 20 pts |
| 3 | Budget for Disruption | Medium | verifier | 20 min | 20 pts |
| 4 | Who Gets Evicted First | Medium | verifier | 20 min | 20 pts |
| 5 | Guarantee It | Medium | verifier | 20 min | 20 pts |
| 6 | Drain Gracefully | Medium | verifier | 20 min | 20 pts |
| 7 | Page at 3am | Medium | verifier | 30 min | 25 pts |

### Challenge Objectives

**1. Autoscale Under Load:** A deployment ships with CPU requests but no autoscaler — scaling is a manual pager. Wire up a Horizontal Pod Autoscaler on CPU utilization, then prove the spec with the verifier.
**2. Zero-Downtime Rollout:** A Deployment ships on default rollout settings, so every deploy briefly drops capacity and serves traffic to not-yet-ready pods. Retune the RollingUpdate strategy, add a readinessProbe, and gate rollout progress with minReadySeconds — then prove it with the verifier.
**3. Budget for Disruption:** A 3-replica service has nothing stopping a node drain or cluster upgrade from evicting every pod at once. Add a PodDisruptionBudget that keeps a minimum available during voluntary disruptions — then prove it with the verifier.
**4. Who Gets Evicted First:** When a node runs out of room, the scheduler decides who dies. Create a high-value PriorityClass and bind your critical payments Deployment to it so it preempts the noisy neighbors instead of being evicted by them — then prove the wiring with the verifier.
**5. Guarantee It:** A latency-sensitive cache ships as Burstable and gets throttled and OOM-reaped under node pressure. Set requests == limits for CPU and memory so every pod lands in the Guaranteed QoS class — then prove it with the verifier.
**6. Drain Gracefully:** A Deployment resets live connections every time a pod is terminated. Teach it to drain: a preStop hook, a grace period that actually covers it, and a readiness probe — then prove it with the verifier.
**7. Page at 3am:** The deploy went green, the pods are Running — and the service is serving zero traffic. Page received. Diagnose the incident with describe/logs/events/endpoints, fix it, and let the verifier confirm the service is healthy again.

---

## Suggested Learning Order

```
Module 1: Reliability Foundations: SLOs, Error Budgets & the Four Golden Signals
  ↓
Module 2: Resource Management & QoS
  ↓
Module 3: Zero-Downtime Rollouts & Rollbacks
  ↓
Module 4: PodDisruptionBudgets & Safe Draining
  ↓
Module 5: Autoscaling: HPA, VPA & Cluster Autoscaler
  ↓
Module 6: SLIs, SLOs, Error Budgets & Alerting
  ↓
Module 7: Incident Response & Production Debugging
  ↓
Challenge 1: Autoscale Under Load
  ↓
Challenge 2: Zero-Downtime Rollout
  ↓
Challenge 3: Budget for Disruption
  ↓
Challenge 4: Who Gets Evicted First
  ↓
Challenge 5: Guarantee It
  ↓
Challenge 6: Drain Gracefully
  ↓
Challenge 7: Page at 3am
```

> **Track your progress** using the platform — solved challenges show a checkmark on the course page, and each module page shows "Module X of Y" so you always know where you are.
