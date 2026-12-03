# Observability Deep-Dive (LGTM) — Learning Path & Syllabus

> **Difficulty:** Advanced  
> **Estimated time:** 14–18 h  
> **Prerequisites:** Course 1, Course 2 (SRE) recommended, Runs the kube-prometheus-stack (labs/bootstrap/install-monitoring.sh)  
> **Topics:** observability, prometheus, loki, grafana, tempo, opentelemetry

---

## About This Course

Hands-on LGTM: Prometheus & PromQL, Loki & LogQL, Grafana dashboards, Tempo tracing, OpenTelemetry instrumentation, correlating metrics/logs/traces, alerting & burn-rate SLOs, and taming high cardinality at 100GB+/day scale.

---

## Modules

This course has **6 guided reading modules**. Work through them in order — each ends with a Checkpoint section to test your understanding before moving on.

### Module 01: Metrics & Prometheus

> **Module 01 · Course 06** — You're already pushing 100 GB+/day through an LGTM stack in production. This module is about understanding every layer of the pipeline that sits between an application and a Prometheus query so you can operate it, not just consume it.

### Module 02: PromQL That Earns Its Keep

> **Module 02 · Course 06** — PromQL is a time-series query language with a handful of sharp edges that trip up even experienced users. This module covers the constructs you'll reach for daily: rate/increase, aggregation, histogram percentiles, recording rules, and the failure modes that produce silently wrong answers.

### Module 03: Logs & Loki

> **Module 03 · Course 06** — Loki's tagline is "like Prometheus, but for logs." The analogy is closer than it sounds: Loki indexes labels and stores compressed log chunks, just as Prometheus indexes labels and stores sample chunks. If you understood the Prometheus cardinality lesson, half of Loki is already clear to you.

### Module 04: Tracing with Tempo & OpenTelemetry

> **Module 04 · Course 06** — Metrics tell you *what* broke. Logs tell you *what* was recorded. Traces tell you *where the time went* and *which service caused it*. This module wires up distributed tracing end-to-end: OTel SDK → Collector pipeline → Grafana Tempo. By the end you can jump from a Prometheus histogram spike directly into the offending trace.

### Module 05: Grafana & Correlating Signals

> **Module 05 · Course 06** — A Grafana dashboard is not a collection of panels. It is a decision-making surface. This module covers the mechanics of datasources, variables, and panel wiring — then the part that actually earns your salary: correlating a metrics spike with the right log lines and the right trace in a single click, without manually copy-pasting timestamps.

### Module 06: Alerting, SLOs & Cardinality at Scale

> **Module 06 · Course 06** — When you run 100 GB+/day through a pipeline, two problems make each other worse: the alert configuration that felt reasonable at 10 GB/day now produces storms, and the high-cardinality metrics that seemed harmless cause Prometheus to OOM-kill itself. This module covers both, plus the SLO alerting model that replaces ad-hoc threshold alerts with principled burn-rate math.

---

## Challenges

This course has **6 hands-on challenges**. Each challenge plants a scenario in your terminal; you investigate and capture the flag.

| # | Challenge | Difficulty | Type | Est. | Points |
|---|-----------|-----------|------|------|--------|
| 1 | Scrape My App | Medium | verifier | 30 min | 20 pts |
| 2 | PromQL Hunt | Medium | discovery | 25 min | 20 pts |
| 3 | LogQL Needle | Medium | discovery | 25 min | 20 pts |
| 4 | Fire an Alert | Hard | verifier | 30 min | 25 pts |
| 5 | SLO Recording Rule | Hard | verifier | 35 min | 25 pts |
| 6 | Dashboard as Code | Medium | verifier | 25 min | 20 pts |

### Challenge Objectives

**1. Scrape My App:** Wire a metrics-emitting app into the kube-prometheus-stack by creating the Service and ServiceMonitor that tell Prometheus where to scrape.
**2. PromQL Hunt:** A running app emits a custom Prometheus metric that carries the flag in one of its labels. Write a PromQL query to extract it.
**3. LogQL Needle:** A noisy pod logs thousands of lines. One contains the flag. Find it with LogQL in Grafana/Loki — or fall back to kubectl logs if Loki isn't installed.
**4. Fire an Alert:** Author a PrometheusRule that defines a real alerting rule with an expression, a 'for' duration, and a severity label — the minimum viable alert an on-call engineer will trust.
**5. SLO Recording Rule:** Author a PrometheusRule with a recording rule that computes a request-success SLI ratio — the foundational PromQL pattern behind every SLO dashboard and burn-rate alert.
**6. Dashboard as Code:** Ship a Grafana dashboard via a ConfigMap with the grafana_dashboard=1 label — the kube-prometheus-stack sidecar auto-imports it, giving you GitOps-able dashboards with zero Grafana UI clicks.

---

## Suggested Learning Order

```
Module 1: Metrics & Prometheus
  ↓
Module 2: PromQL That Earns Its Keep
  ↓
Module 3: Logs & Loki
  ↓
Module 4: Tracing with Tempo & OpenTelemetry
  ↓
Module 5: Grafana & Correlating Signals
  ↓
Module 6: Alerting, SLOs & Cardinality at Scale
  ↓
Challenge 1: Scrape My App
  ↓
Challenge 2: PromQL Hunt
  ↓
Challenge 3: LogQL Needle
  ↓
Challenge 4: Fire an Alert
  ↓
Challenge 5: SLO Recording Rule
  ↓
Challenge 6: Dashboard as Code
```

> **Track your progress** using the platform — solved challenges show a checkmark on the course page, and each module page shows "Module X of Y" so you always know where you are.
