# The LGTM Stack, Operated — Learning Path & Syllabus

> **Difficulty:** Advanced → Insane  
> **Estimated time:** 16–22 h  
> **Prerequisites:** Course 6 (Observability) recommended, Course 1 + Helm, A kind cluster with RAM headroom — the stack is heavy  
> **Topics:** grafana, loki, tempo, mimir, alloy, opentelemetry, observability

---

## About This Course

Run Grafana's LGTM stack, not just query it: deploy and operate Loki (logs), Grafana (dashboards & alerting), Tempo (traces), Mimir (metrics at scale) and Alloy / OpenTelemetry Collector on Kubernetes — multi-tenancy, object storage, retention, cardinality, LogQL/TraceQL/PromQL in anger, dashboards-as-code, and the cost/scale tradeoffs a Grafana-Labs SRE lives in. Complements Course 6 (which instruments your app); this one operates the platform.

---

## Modules

This course has **6 guided reading modules**. Work through them in order — each ends with a Checkpoint section to test your understanding before moving on.

### Module 01: The Grafana LGTM Stack, Mapped

> **Module 01 · Course 17** — Before you operate a stack, you need to know what each component actually does, where its boundary with its neighbors is, and when to reach for the monolithic tarball versus the ten-component microservices Helm chart. This module draws the map.

### Module 02: Mimir: Metrics at Scale

> **Module 02 · Course 17** — Prometheus works until you need multi-tenancy, more than a few months of retention, or more write throughput than a single node can handle. Mimir solves all three. This module maps the exact path a metric sample takes from your Prometheus `remote_write` block to a Grafana panel, and every place you can put a foot wrong along the way.

### Module 03: Loki: Logs at Scale

> **Module 03 · Course 17** — Loki's design is deliberately unusual: it indexes nothing about the content of log lines, only the labels that identify the stream. That constraint makes the write path cheap and forces a discipline at labeling time that most teams discover too late. This module makes you dangerous with Loki before you ever write a label wrong.

### Module 04: Tempo: Distributed Tracing

> **Module 04 · Course 17** — Metrics tell you *what* broke. Logs tell you *what happened*. Traces tell you *why* — across every service, queue, and database that touched the request. Tempo is Grafana's horizontally-scalable trace store. This module covers how it ingests, stores, and lets you query traces, and how to pull it into the same cost/cardinality conversation you're already having with Mimir.

### Module 05: Alloy & the OpenTelemetry Collector

> **Module 05 · Course 17** — Every signal your app emits has to travel somewhere. Whether you call it the "agent layer," the "collector tier," or the "pipeline," this is the component that receives, transforms, and routes telemetry. You have two serious options in the LGTM ecosystem: **Grafana Alloy** (the successor to the Agent, Promtail, and the old Grafana Agent Flow) and the **OpenTelemetry Collector**. This module covers both, explains when to use which, and digs into the operational failure modes that will cost you data in production.

### Module 06: Operating LGTM in Production

> **Module 06 · Course 17** — Deploying LGTM is a morning's work. Running it for 12 months without it becoming a reliability liability, a cost surprise, or a cardinality timebomb is the SRE's actual job. This module is deliberately Grafana-Labs-shaped: multi-tenancy, object storage lifecycle, retention, compaction, the observability-of-observability problem, and the SLO conversation nobody has until something breaks.

---

## Challenges

This course has **6 hands-on challenges**. Each challenge plants a scenario in your terminal; you investigate and capture the flag.

| # | Challenge | Difficulty | Type | Est. | Points |
|---|-----------|-----------|------|------|--------|
| 1 | Deploy Grafana with a Live Datasource | Hard | verifier | 35 min | 25 pts |
| 2 | Ship Loki in Monolithic Mode | Hard | verifier | 40 min | 25 pts |
| 3 | Mimir Remote-Write with Multi-Tenant OrgID | Hard | verifier | 50 min | 30 pts |
| 4 | Tempo — Ship the Trace Receiver | Hard | verifier | 35 min | 30 pts |
| 5 | Alloy — Wire the OTel Pipeline | Hard | verifier | 40 min | 30 pts |
| 6 | Dashboards and Alerts as Code | Hard | verifier | 30 min | 25 pts |

### Challenge Objectives

**1. Deploy Grafana with a Live Datasource:** Helm-install Grafana into dojo-lgtm and provision a datasource via a ConfigMap the sidecar auto-loads — without restarting Grafana.
**2. Ship Loki in Monolithic Mode:** Deploy Loki (singleBinary / monolithic mode) into dojo-lgtm and push a real log line via logcli — then query it back with LogQL.
**3. Mimir Remote-Write with Multi-Tenant OrgID:** Deploy Mimir (mimir-distributed, small values) and author a remote_write config (ConfigMap or Prometheus CR) that targets Mimir with X-Scope-OrgID set — proving the multi-tenant push path is wired up.
**4. Tempo — Ship the Trace Receiver:** Install Grafana Tempo into dojo-lgtm with its OTLP receiver enabled, verify the service exposes gRPC/HTTP OTLP ports, and run a TraceQL query to confirm the pipeline is live.
**5. Alloy — Wire the OTel Pipeline:** Deploy Grafana Alloy (or an OTel Collector) into dojo-lgtm with a three-stage pipeline: OTLP receiver → batch/memory_limiter processor → exporter to Loki, Tempo, or Mimir.
**6. Dashboards and Alerts as Code:** Ship a Grafana dashboard as a labeled ConfigMap and an alert rule as a PrometheusRule (or Grafana provisioning ConfigMap) — both version-controlled, both auto-discovered by Grafana.

---

## Suggested Learning Order

```
Module 1: The Grafana LGTM Stack, Mapped
  ↓
Module 2: Mimir: Metrics at Scale
  ↓
Module 3: Loki: Logs at Scale
  ↓
Module 4: Tempo: Distributed Tracing
  ↓
Module 5: Alloy & the OpenTelemetry Collector
  ↓
Module 6: Operating LGTM in Production
  ↓
Challenge 1: Deploy Grafana with a Live Datasource
  ↓
Challenge 2: Ship Loki in Monolithic Mode
  ↓
Challenge 3: Mimir Remote-Write with Multi-Tenant OrgID
  ↓
Challenge 4: Tempo — Ship the Trace Receiver
  ↓
Challenge 5: Alloy — Wire the OTel Pipeline
  ↓
Challenge 6: Dashboards and Alerts as Code
```

> **Track your progress** using the platform — solved challenges show a checkmark on the course page, and each module page shows "Module X of Y" so you always know where you are.
