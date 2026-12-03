# OpenTelemetry in Production — Learning Path & Syllabus

> **Difficulty:** Advanced  
> **Estimated time:** 20–28 h  
> **Prerequisites:** Course 06 (LGTM Observability), Kubernetes fundamentals, Familiarity with Prometheus metrics and distributed tracing concepts  
> **Topics:** observability, opentelemetry, tracing, metrics, logs, otel-collector, sampling, instrumentation, kubernetes-operator

---

## About This Course

Go beyond basic observability and master OpenTelemetry as a production system. This course covers the full OTel specification — signals, semantic conventions, SDK internals, and the Collector pipeline model — then dives deep into traces with W3C context propagation and B3, metrics instruments including Histograms and exemplars, log correlation via trace_id/span_id, and the OTel Collector's receiver/processor/exporter architecture. Advanced modules tackle auto-instrumentation for Java, Node.js, and Python using the OTel Operator's Instrumentation CR, head-based vs tail-based sampling strategies including Jaeger remote sampling, and running the OTel Operator on Kubernetes with the OpenTelemetryCollector CR, target allocator, and Prometheus CRD bridge. Eight hands-on cluster challenges put you in front of real breakage: broken context propagation, misconfigured exemplars, Collector pipeline fanout, operator-injected Java agents, tail sampling policies, OTLP log correlation, cardinality explosions, and full Instrumentation CR authoring.

---

## Modules

This course has **8 guided reading modules**. Work through them in order — each ends with a Checkpoint section to test your understanding before moving on.

### Module 01: OpenTelemetry Fundamentals: Signals, Conventions, and the Specification

> **Module 01 · Course 52** — OpenTelemetry is not a monitoring tool. It is a *telemetry framework* — a vendor-neutral, cross-language system for generating, collecting, and exporting observability signals. This module explains what it actually is, what it is not, and why it exists.

### Module 02: Traces and Spans: Context Propagation, Baggage, and Sampling

> **Module 02 · Course 52** — A trace spanning three services is only possible because a tiny piece of data — the span context — flows through every service boundary. This module covers how that propagation works at the wire level, what baggage is, and how sampling decisions attach to it.

### Module 03: Metrics Instruments: Counter, Gauge, Histogram, ExponentialHistogram, and Exemplars

> **Module 03 · Course 52** — OTel's metrics API defines six instrument types with precise semantics. Choosing the wrong instrument produces misleading data or breaks aggregation. This module covers each type, when to use it, and how exemplars link your metrics histograms to specific traces.

### Module 04: Logs with OpenTelemetry: Correlation, OTLP Export, and Structured Logging

> **Module 04 · Course 52** — OTel's log data model is the final piece of the three-signal picture. This module covers how log records carry trace context, how the OTLP log exporter works, and what structured logging looks like in practice with OTel.

### Module 05: OTel Collector: Receivers, Processors, Exporters, and Pipeline Architecture

> **Module 05 · Course 52** — The OpenTelemetry Collector is a standalone binary that sits between your instrumented applications and your observability backends. This module covers every component type in the Collector and explains why running it as an agent vs. gateway changes your architecture significantly.

### Module 06: Auto-Instrumentation: Java Agent, Node.js, Python, and Operator Injection

> **Module 06 · Course 52** — Zero-code instrumentation lets you add traces, metrics, and logs to existing applications without changing a line of application code. This module covers how auto-instrumentation works for the three major language stacks and how the OTel Operator automates injection in Kubernetes.

### Module 07: Sampling Strategies: Head-Based, Tail-Based, Jaeger Remote, and Probabilistic

> **Module 07 · Course 52** — Sampling is how you manage trace volume without losing signal. Instrument everything; sample intelligently. This module covers the full spectrum of OTel sampling options, from trivial head-based to complex tail-based policies, and explains the trade-offs that matter in production.

### Module 08: OTel Operator on Kubernetes: Instrumentation CR, OpenTelemetryCollector CR, Target Allocator, and Prometheus CRD Bridge

> **Module 08 · Course 52** — The OpenTelemetry Operator extends Kubernetes with custom resources that declaratively manage Collectors and auto-instrumentation. This module covers every resource type, the target allocator for distributed tail sampling, and the Prometheus CRD bridge for Prometheus-native metrics pipelines.

---

## Challenges

This course has **8 hands-on challenges**. Each challenge plants a scenario in your terminal; you investigate and capture the flag.

| # | Challenge | Difficulty | Type | Est. | Points |
|---|-----------|-----------|------|------|--------|
| 1 | Trace Propagation Gap | Hard | verifier | 45 min | 100 pts |
| 2 | Exemplar Linking | Hard | verifier | 40 min | 100 pts |
| 3 | Collector Pipeline Fanout | Insane | verifier | 60 min | 150 pts |
| 4 | Auto-Instrument Java with OTel Operator | Hard | verifier | 45 min | 100 pts |
| 5 | Tail Sampling Processor | Hard | verifier | 50 min | 100 pts |
| 6 | OTLP Log Correlation | Medium | verifier | 35 min | 75 pts |
| 7 | Metric Cardinality Bomb | Hard | discovery | 40 min | 100 pts |
| 8 | OTel Operator Instrumentation CR | Insane | verifier | 60 min | 150 pts |

### Challenge Objectives

**1. Trace Propagation Gap:** Two microservices are deployed with broken W3C traceparent propagation — the downstream service never receives the trace context. Fix the ConfigMap that controls header forwarding so that the trace ID written by a sidecar verifier matches between the two services.
**2. Exemplar Linking:** Configure an OTel Collector pipeline and Prometheus scrape config so that histogram metrics carry exemplars with trace_id. The setup deploys a Collector with an intentionally broken exemplar configuration; fix both the Collector ConfigMap and the Prometheus scrape ConfigMap to enable exemplar storage.
**3. Collector Pipeline Fanout:** An OTel Collector is deployed with a single-exporter traces pipeline. Reconfigure the Collector ConfigMap to route error spans to a dedicated 'errors-only' exporter while also forwarding all spans to a second exporter — a fanout pipeline with per-error-status routing using the filter processor.
**4. Auto-Instrument Java with OTel Operator:** A Java Spring Boot pod is deployed without OTel instrumentation. Create an Instrumentation CR and annotate the Deployment to inject the Java OTel agent via the OTel Operator. The flag is emitted when verify.sh confirms JAVA_TOOL_OPTIONS contains javaagent in the pod's environment.
**5. Tail Sampling Processor:** An OTel Collector is deployed without a tail_sampling processor. Add a tail_sampling processor to the Collector ConfigMap that keeps 100% of error spans and 10% of success spans. Verify.sh checks the ConfigMap for the correct processor configuration.
**6. OTLP Log Correlation:** A log-generating app writes logs to stdout without trace_id. Configure the OTLP log exporter (via a ConfigMap) to include trace_id in log records. A log-forwarder sidecar reads the app's logs and writes a summary ConfigMap; verify.sh checks that ConfigMap contains the trace_id field.
**7. Metric Cardinality Bomb:** An OTel Collector is deployed with an intentional high-cardinality label (user_id on a request counter). Identify the cardinality violation in the Collector ConfigMap, then find the flag hidden in a Kubernetes annotation on that ConfigMap.
**8. OTel Operator Instrumentation CR:** Create an Instrumentation CR targeting a Node.js deployment, setting OTEL_SERVICE_NAME and OTEL_EXPORTER_OTLP_ENDPOINT. After the operator injects env vars into the pod, verify.sh confirms the target pod has the correct OTel env vars present.

---

## Suggested Learning Order

```
Module 1: OpenTelemetry Fundamentals: Signals, Conventions, and the Specification
  ↓
Module 2: Traces and Spans: Context Propagation, Baggage, and Sampling
  ↓
Module 3: Metrics Instruments: Counter, Gauge, Histogram, ExponentialHistogram, and Exemplars
  ↓
Module 4: Logs with OpenTelemetry: Correlation, OTLP Export, and Structured Logging
  ↓
Module 5: OTel Collector: Receivers, Processors, Exporters, and Pipeline Architecture
  ↓
Module 6: Auto-Instrumentation: Java Agent, Node.js, Python, and Operator Injection
  ↓
Module 7: Sampling Strategies: Head-Based, Tail-Based, Jaeger Remote, and Probabilistic
  ↓
Module 8: OTel Operator on Kubernetes: Instrumentation CR, OpenTelemetryCollector CR, Target Allocator, and Prometheus CRD Bridge
  ↓
Challenge 1: Trace Propagation Gap
  ↓
Challenge 2: Exemplar Linking
  ↓
Challenge 3: Collector Pipeline Fanout
  ↓
Challenge 4: Auto-Instrument Java with OTel Operator
  ↓
Challenge 5: Tail Sampling Processor
  ↓
Challenge 6: OTLP Log Correlation
  ↓
Challenge 7: Metric Cardinality Bomb
  ↓
Challenge 8: OTel Operator Instrumentation CR
```

> **Track your progress** using the platform — solved challenges show a checkmark on the course page, and each module page shows "Module X of Y" so you always know where you are.
