# OpenTelemetry Fundamentals: Signals, Conventions, and the Specification

> **Module 01 · Course 52** — OpenTelemetry is not a monitoring tool. It is a *telemetry framework* — a vendor-neutral, cross-language system for generating, collecting, and exporting observability signals. This module explains what it actually is, what it is not, and why it exists.

---

## Why OpenTelemetry Exists

Before OTel, every vendor had its own agent: Datadog's tracer, Jaeger's client, Prometheus's client library, Fluentd's logger. Switching vendors meant rewriting instrumentation. Code was tightly coupled to observability backends.

OpenCensus (Google) and OpenTracing (CNCF) tried to solve this independently but with incompatible APIs. In 2019, they merged into **OpenTelemetry**, which became a CNCF graduated project by 2024.

The core promise: instrument once, export anywhere.

---

## Three Signals

OTel defines three *telemetry signals*. Each is a distinct data model with its own API, SDK, and wire format.

### Traces

A trace represents the lifecycle of a single request across services. It is a directed acyclic graph of **spans**. Each span records:
- Operation name
- Start/end timestamps
- Attributes (key-value metadata)
- Status (OK, ERROR, UNSET)
- Events (timestamped messages inside the span)
- Links (references to other spans — useful for async workflows)
- Parent span ID (establishes the tree structure)

Traces answer: *what happened, in what order, and how long did each step take?*

### Metrics

Metrics are numeric measurements aggregated over time. OTel defines a data model with six instrument types (covered in Module 03). Unlike traces, metrics are pre-aggregated — you don't store every individual measurement, you store statistical summaries.

Metrics answer: *what is the system doing right now, and how has it changed over time?*

### Logs

Logs are timestamped, structured records of discrete events. OTel's log model correlates log records to traces via `trace_id` and `span_id` fields, enabling you to jump from a Prometheus alert → a trace → the exact log line from that request.

Logs answer: *what exactly happened at this moment in this process?*

---

## The Three Layers: Specification, API, SDK

This distinction is critical. Many engineers conflate them.

### Specification

The [OTel Specification](https://opentelemetry.io/docs/specs/otel/) is a language-agnostic document that defines:
- The data model for each signal
- The API interfaces that *any* OTel-compliant library must implement
- The behavior of the SDK (default propagators, samplers, exporters)
- The OTLP wire protocol (protobuf + gRPC/HTTP)
- Semantic conventions (what `http.method`, `db.system`, `k8s.pod.name` mean)

The spec is normative. If a Go library calls itself OTel-compliant but its span context propagation diverges from the spec, it is not compliant.

### API

The API is a minimal, stable interface with no concrete implementation. It is what application code imports. If no SDK is registered, the API is a no-op — zero overhead.

This is deliberate. Library authors (database drivers, HTTP frameworks, ORMs) can add OTel instrumentation using only the API. Users who don't want telemetry pay zero cost.

```go
// This is the API — no concrete behavior without an SDK
tracer := otel.GetTracerProvider().Tracer("my-service")
ctx, span := tracer.Start(ctx, "process-order")
defer span.End()
```

### SDK

The SDK is the concrete implementation of the API. It contains:
- Samplers (which spans to record)
- Processors (what to do with spans before export)
- Exporters (how to serialize and send spans — OTLP, Zipkin, Jaeger, stdout)
- Resource detection (attaching `service.name`, `k8s.pod.name`, etc.)

Application owners configure and initialize the SDK. The SDK registers itself with the API's global provider.

```go
// SDK initialization — done once at startup
exporter, _ := otlptracehttp.New(ctx)
tp := sdktrace.NewTracerProvider(
    sdktrace.WithBatcher(exporter),
    sdktrace.WithResource(resource.NewWithAttributes(
        semconv.SchemaURL,
        semconv.ServiceNameKey.String("order-service"),
    )),
)
otel.SetTracerProvider(tp)
```

---

## Semantic Conventions

Semantic conventions are OTel's shared vocabulary — a registry of attribute names and values that every language and framework should use for the same concept.

Examples:

| Attribute | Meaning |
|-----------|---------|
| `http.request.method` | HTTP verb: GET, POST, etc. |
| `http.response.status_code` | HTTP response status |
| `db.system` | Database type: `postgresql`, `redis`, `mongodb` |
| `messaging.system` | Messaging system: `kafka`, `rabbitmq` |
| `k8s.pod.name` | Kubernetes pod name |
| `service.name` | The logical service name — the most important resource attribute |

Semantic conventions are versioned and published at [opentelemetry.io/docs/specs/semconv/](https://opentelemetry.io/docs/specs/semconv/). They are **stability-graduated** — some are stable, some experimental.

Why do they matter? Because dashboards, alert rules, and service maps in backends (Jaeger, Grafana, Honeycomb) depend on knowing that `http.response.status_code` means the same thing across Java, Go, and Python services.

---

## The OTLP Wire Protocol

OTLP (OpenTelemetry Protocol) is the standard data format for exporting OTel signals. It is:
- Defined as Protocol Buffers
- Transported over gRPC (port 4317) or HTTP/JSON (port 4318)
- Used by SDKs to export to the Collector
- Used by the Collector to forward to backends

Every OTel SDK has an OTLP exporter. Every OTel-compliant backend speaks OTLP. The Collector speaks nothing but OTLP internally — it converts other formats (Zipkin, Prometheus remote_write, etc.) at the edge.

---

## OTel vs. Vendor Agents: When to Use Which

| Situation | Use |
|-----------|-----|
| New greenfield service, vendor-neutral | OTel SDK with OTLP to Collector |
| Legacy app with Datadog agent already deployed | Keep vendor agent; consider OTel for new services |
| You need to change backends without code changes | OTel — Collector routes to any backend |
| Java Spring Boot in K8s | OTel Java agent via OTel Operator |
| Proprietary sampling decisions in production | OTel Collector tail sampling |

The key insight: OTel *generates and exports* telemetry. It does not *store or visualize* it. You still need Jaeger/Tempo (traces), Prometheus/Mimir (metrics), Loki/Elasticsearch (logs) on the backend. OTel is the *pipeline*, not the destination.

---

## Key Terms Reference

| Term | Definition |
|------|-----------|
| Signal | A category of telemetry: traces, metrics, or logs |
| Span | A single timed operation within a trace |
| TraceContext | The (TraceID, SpanID, TraceFlags) tuple propagated across service boundaries |
| Resource | Static attributes describing the entity producing telemetry (service.name, k8s.pod.name) |
| Attribute | A key-value pair attached to a span, metric data point, or log record |
| Exporter | The component that serializes and sends telemetry to a backend |
| Propagator | Encodes/decodes TraceContext into/from carrier formats (HTTP headers, Kafka headers) |
| Collector | The standalone proxy/agent that receives, processes, and exports OTel data |
| OTLP | OpenTelemetry Protocol — the wire format for OTel data |
| Instrumentation Library | A package that adds OTel spans to a framework (e.g., `opentelemetry-instrumentation-django`) |
