# Traces and Spans: Context Propagation, Baggage, and Sampling

> **Module 02 · Course 52** — A trace spanning three services is only possible because a tiny piece of data — the span context — flows through every service boundary. This module covers how that propagation works at the wire level, what baggage is, and how sampling decisions attach to it.

---

## The Span Context

Every span has a **SpanContext** — the immutable, serializable identity of a span. It has four fields:

| Field | Size | Purpose |
|-------|------|---------|
| `TraceId` | 128 bits | Globally unique identifier for the entire trace |
| `SpanId` | 64 bits | Identifier for this specific span |
| `TraceFlags` | 8 bits | Bit flags — LSB is the `sampled` flag |
| `TraceState` | String | Vendor-specific key-value pairs (e.g., `dd=s:1,p:abc123`) |

The `sampled` flag in TraceFlags is the signal that head-based sampling has decided to record this trace. If the upstream service set `sampled=1`, downstream services should record the trace too. This is **head-based sampling** — the decision is made at the root span.

---

## W3C TraceContext: The Standard Format

[W3C TraceContext](https://www.w3.org/TR/trace-context/) is the IETF-standardized format for propagating span context in HTTP headers. OTel uses it by default.

Two headers:

### `traceparent`

```
traceparent: 00-4bf92f3577b34da6a3ce929d0e0e4736-00f067aa0ba902b7-01
              ^  ^                                ^               ^
              v  TraceId (32 hex)                 SpanId (16 hex) Flags
              version
```

- Version `00` is the only defined version
- TraceId: 32 lowercase hex chars (128 bits)
- SpanId: 16 lowercase hex chars (64 bits)
- Flags: 2 hex chars — `01` = sampled, `00` = not sampled

### `tracestate`

```
tracestate: vendorname1=opaqueValue1,vendorname2=opaqueValue2
```

TraceState carries vendor-specific metadata alongside the standard context. Vendors use it for things like sampling rates, root span info, or correlation IDs specific to their backend. It travels through the entire request chain unmodified (except the current vendor may update its own key).

---

## B3 Propagation: The Legacy Format

B3 is Zipkin's propagation format. It predates W3C TraceContext and is still common in older services, Spring Boot (pre-3.x default), and Istio/Envoy service mesh.

**Single-header format:**
```
b3: {traceId}-{spanId}-{samplingState}-{parentSpanId}
b3: 80f198ee56343ba864fe8b2a57d3eff7-e457b5a2e4d86bd1-1
```

**Multi-header format:**
```
X-B3-TraceId: 80f198ee56343ba864fe8b2a57d3eff7
X-B3-SpanId: e457b5a2e4d86bd1
X-B3-Sampled: 1
X-B3-ParentSpanId: 05e3ac9a4f6e3b90   (optional, absent for root span)
```

OTel SDKs support both. Configure which propagators are active:

```python
from opentelemetry.propagators.composite import CompositePropagator
from opentelemetry.propagators.b3 import B3MultiFormat
from opentelemetry import propagate

propagate.set_global_textmap(CompositePropagator([
    TraceContextTextMapPropagator(),  # W3C first
    B3MultiFormat(),                   # B3 fallback
]))
```

This composite propagator extracts from either format and injects W3C on outbound requests.

---

## Parent-Child Span Relationships

When service A calls service B, the span created in B is a *child* of the span in A. This is tracked via the ParentSpanId — the child stores the parent's SpanId.

```
Trace: 4bf92f3577b34da6a3ce929d0e0e4736

[api-gateway]      span: 00f067aa0ba902b7  parent: none    (root)
  [user-service]   span: a3ce929d0e0e4736  parent: 00f067aa0ba902b7
    [db-query]     span: b34da6a3ce929d0e  parent: a3ce929d0e0e4736
  [order-service]  span: 4f6e3b9005e3ac9a  parent: 00f067aa0ba902b7
```

The critical rule: **context propagation must carry the current SpanId as the parent SpanId for the next service**. If you propagate the TraceId but forget to update the SpanId, every downstream service creates a root span, breaking the tree.

---

## Baggage

Baggage is a separate propagation mechanism for user-defined key-value data. It piggybacks on the same `baggage` HTTP header (W3C Baggage spec).

```
baggage: userId=alice,tenantId=acme-corp,experiment=checkout-v2
```

Unlike TraceContext, baggage is *not* tied to a specific span — it flows through every service in the request chain and is accessible by any service that reads it.

**Use cases:**
- Passing a `userId` to deep services without adding it to every RPC call signature
- Propagating feature flag state (which experiment variant this request is in)
- Injecting a `tenantId` for multi-tenant log filtering

**Warning — cardinality:** Baggage values are attached to every span as attributes if you use the `BaggageSpanProcessor`. A `userId` baggage value will make your trace cardinality explode. Use baggage for low-cardinality data only.

```go
ctx = baggage.ContextWithBaggage(ctx, baggage.NewBaggage(
    baggage.NewMember("userId", "alice"),
))
// Downstream services:
b := baggage.FromContext(ctx)
userId := b.Member("userId").Value()
```

---

## Span Links

A span can reference other spans via **Links** — useful for async workflows where there is no parent-child relationship but correlation exists.

Example: a Kafka consumer creates a new trace root for each message, but links back to the producer span that wrote the message.

```go
_, span := tracer.Start(ctx, "process-kafka-message",
    trace.WithLinks(trace.Link{
        SpanContext: producerSpanCtx,
        Attributes: []attribute.KeyValue{
            attribute.String("messaging.link.reason", "kafka.consumed"),
        },
    }),
)
```

---

## Head-Based Sampling: Decisions at the Root

Head-based sampling decides at the root span whether to record the trace. The decision travels with the `sampled` flag in TraceContext, so all downstream services record or drop in agreement.

OTel SDK samplers (configured on the TracerProvider):

| Sampler | Behavior |
|---------|---------|
| `AlwaysOn` | Record all traces |
| `AlwaysOff` | Drop all traces |
| `TraceIdRatioBased(0.1)` | Sample 10% based on TraceId hash |
| `ParentBased(root)` | Respect parent's decision; use `root` sampler for root spans |

The most common production setup: `ParentBased(TraceIdRatioBased(0.01))` — sample 1% of new traces, but always follow the parent's decision for child spans (so you don't break partial traces).

---

## The Cost of a Dropped Trace

If `sampled=0`, the SDK still creates the span context and propagates it. The span exists in memory but is never exported. This means:
- Context propagation still works (trace IDs still flow)
- No data is sent to the backend
- The `BaggageSpanProcessor` still attaches baggage, but the span is discarded

The implication: sampling at the SDK affects export cost but not propagation correctness. A trace with `sampled=0` can still be "continued" by a downstream service that decides to force-sample it (by creating a new trace — but this breaks correlation).

---

## Propagation Failure Modes (Common in Production)

1. **Missing outbound injection**: HTTP client creates a span but forgets to call `propagator.Inject(ctx, carrier)` before the request. The downstream service creates a new root span — the trace breaks into two disconnected traces.

2. **Wrong carrier**: SDK injects into HTTP headers but the client uses a custom gRPC metadata key. Headers are present but invisible to the receiver.

3. **Format mismatch**: Service A sends B3 multi-header, service B only reads W3C `traceparent`. The B3 headers pass through uncorrelated.

4. **Context not threaded**: In async code (goroutines, thread pools, Celery tasks), the context must be explicitly passed. If you use a goroutine pool and don't pass the context, spans lose their parent.

5. **Span context extracted from wrong carrier level**: Extracting from the outer HTTP envelope but the actual trace headers are inside the message body (e.g., Kafka message headers vs. payload).

Diagnosing these: look for spans with no `parent_span_id` in services that should always be called by another service. A root span in `payment-service` when it's always called by `checkout-service` is a propagation failure.

---

## Debugging Trace Propagation

| Symptom | Likely cause | Fix |
|---------|-------------|-----|
| Trace broken into two disconnected root spans at a service boundary | Outbound HTTP client not calling `propagator.Inject(ctx, carrier)` | Add injection before the outbound call; use auto-instrumentation to handle this automatically |
| B3 headers present but ignored by downstream service | Downstream service only reads W3C `traceparent` | Configure `CompositePropagator([TraceContextPropagator(), B3MultiFormat()])` on the downstream service to accept both formats |
| Baggage values arrive at service B but not service C | Service B reads baggage but does not propagate it on outbound calls | Ensure baggage propagation is in the propagator chain on every service; it must be explicitly injected on each outbound request |
| `sampled=0` traces showing up in backend | Backend is using a sampler that overrides the upstream decision | Use `ParentBased` sampler so child services respect the parent's `sampled` flag |
| Trace shows as a flat list (all root spans, no tree) | Parent SpanId not updated correctly; services propagating TraceId but not SpanId | Confirm propagator extracts the correct SpanId as the parent for the new child span; check for context extraction from wrong carrier |
| Context lost in Kafka message processing | Consumer not extracting trace context from Kafka message headers | Extract from `ConsumerRecord.headers()` using `propagator.extract(ctx, record.headers())`; use span Links for async correlation |
| Async goroutine / thread pool losing context | Context not passed explicitly to the new goroutine/thread | Pass `ctx` explicitly; use `trace.ContextWithSpan(ctx, span)` before spawning; never use global state in async paths |

### Diagnose each

```bash
# Inspect propagation headers on outbound HTTP (trace the wire)
# Add a logging middleware or use the debug exporter to see span context
# In the Collector: transform processor to log trace context

# Check for orphaned root spans in Jaeger/Tempo
# Look for spans in service B that have no parentSpanId when they should always be called by service A
# In Jaeger UI: "Find traces" → filter by service → look for traces with only one service

# Verify W3C header injection in a test
curl -v -H "traceparent: 00-4bf92f3577b34da6a3ce929d0e0e4736-00f067aa0ba902b7-01" \
  http://my-service/api/endpoint
# Then check that the response or logs show the same traceId
```

---

## Checkpoint

You're ready for the next module when you can, without looking anything up:

1. Name the four fields in a SpanContext and state what the LSB of TraceFlags signals.
2. Write the W3C `traceparent` header format; identify and explain each component field.
3. Explain the difference between W3C `tracestate` and OTel Baggage; give one production use case for each.
4. Describe what breaks in a trace if service A propagates the TraceId but not the current SpanId to service B.
5. Explain in plain language what `ParentBased(TraceIdRatioBased(0.01))` does for a root span vs. a child span.
6. Explain what a span Link is and give a concrete scenario where you'd use a Link instead of parent-child relationship.
7. Name four common propagation failure modes and state one diagnostic approach for each.
8. Explain why a service that only reads B3 headers will silently miss context from a service that sends only W3C `traceparent`.

➡ Module 03 — Metrics instruments: Counter, Gauge, Histogram, and Exemplars.
