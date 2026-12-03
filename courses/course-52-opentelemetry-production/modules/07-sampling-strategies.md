# Sampling Strategies: Head-Based, Tail-Based, Jaeger Remote, and Probabilistic

> **Module 07 · Course 52** — Sampling is how you manage trace volume without losing signal. Instrument everything; sample intelligently. This module covers the full spectrum of OTel sampling options, from trivial head-based to complex tail-based policies, and explains the trade-offs that matter in production.

---

## Why Sampling Exists

A high-traffic service at 10,000 RPS generates 10,000 traces per second. At ~1KB per trace (compressed), that's 10 MB/s or 864 GB/day — before replication. At Jaeger's default 100MB/s ingest, you'd overflow in seconds.

Sampling solves this by recording only a fraction of traces. The challenge: you want to record 100% of error traces (they're rare and valuable) while sampling down success traces (common and mostly identical).

The ideal: **1% of success traces, 100% of error traces** — but you can only know if a trace has an error *after* all spans are complete. This is the core tension.

---

## Head-Based Sampling

The sampling decision is made at the **root span**, before the trace is complete.

```
Root span created → sampler runs → decision: sample=true/false → flag carried to all child spans
```

Implementations in the OTel SDK:

### `AlwaysOn` / `AlwaysOff`

```python
TracerProvider(sampler=ALWAYS_ON)   # 100% sample rate
TracerProvider(sampler=ALWAYS_OFF)  # 0% — useful for load testing instrumentation overhead
```

### `TraceIdRatioBased`

Deterministic sampling based on a hash of the TraceId. 10% sampling means traces whose `hash(traceId) < 0.1` are sampled.

```python
TracerProvider(sampler=TraceIdRatioBased(0.01))  # 1%
```

Deterministic: given the same TraceId, all SDKs (Java, Go, Python) make the same sampling decision. This means parent-child services agree on sampling without coordinating.

**Problem:** You cannot distinguish error traces from success traces at the root span. If 10% are sampled, you lose 90% of your errors.

### `ParentBased`

Respects the parent's sampling decision. If the upstream service says `sampled=1`, record. If `sampled=0`, don't.

```python
TracerProvider(sampler=ParentBased(
    root=TraceIdRatioBased(0.01),         # 1% for new traces
    remote_parent_sampled=ALWAYS_ON,       # always record if parent said yes
    remote_parent_not_sampled=ALWAYS_OFF,  # always drop if parent said no
    local_parent_sampled=ALWAYS_ON,
    local_parent_not_sampled=ALWAYS_OFF,
))
```

`ParentBased(TraceIdRatioBased(0.01))` is the most common production SDK setup. It achieves consistent sampling across service boundaries: the entry-point service decides, everyone downstream follows.

---

## Tail-Based Sampling

The sampling decision is made **after the entire trace is assembled** — after all spans from all services have been received by the Collector.

This enables policies like: "keep all traces where any span has `status=ERROR`" or "keep traces that took longer than 2s."

### How It Works in the OTel Collector

```yaml
processors:
  tail_sampling:
    decision_wait: 10s      # wait up to 10s for all spans of a trace to arrive
    num_traces: 100000      # max traces held in memory at once
    expected_new_traces_per_sec: 100
    policies:
      - name: errors-policy
        type: status_code
        status_code: {status_codes: [ERROR]}
      - name: slow-traces-policy
        type: latency
        latency: {threshold_ms: 1000}
      - name: probabilistic-policy
        type: probabilistic
        probabilistic: {sampling_percentage: 10}
      - name: composite-policy
        type: and
        and:
          and_sub_policy:
            - name: not-healthcheck
              type: string_attribute
              string_attribute: {key: http.target, values: ["/healthz", "/readyz"], invert_match: true}
            - name: low-rate
              type: probabilistic
              probabilistic: {sampling_percentage: 1}
```

The `and` policy type lets you combine predicates. The `composite` policy type combines policies with weights.

### Tail Sampling Policy Types

| Type | Description |
|------|-------------|
| `always_sample` | Keep everything |
| `probabilistic` | Keep N% of traces |
| `status_code` | Keep traces matching OK/ERROR/UNSET |
| `latency` | Keep traces slower than a threshold |
| `string_attribute` | Match on span attribute string values |
| `numeric_attribute` | Match on span attribute numeric values |
| `rate_limiting` | Keep at most N traces/sec |
| `span_count` | Keep traces with at least N spans |
| `and` | Combine policies with AND |
| `composite` | Combine policies with weighted OR |

### Tail Sampling Scaling Problem

Tail sampling requires all spans from a trace to arrive at the **same Collector instance**. In a multi-replica gateway deployment, spans from the same trace may arrive at different replicas.

Solutions:
1. **Target Allocator** (OTel Operator) — consistent hashing to route all spans by TraceId to the same Collector
2. **Load balancer exporter** — the agent-layer Collector routes by TraceId to a specific gateway replica

```yaml
exporters:
  loadbalancing:
    protocol:
      otlp:
        tls:
          insecure: true
    resolver:
      k8s:
        service: otel-gateway
        ports: [4317]
```

---

## Jaeger Remote Sampling

Jaeger's sampling API lets you change sampling rates at runtime without restarting services. The OTel SDK polls a Jaeger remote sampling endpoint.

```python
from opentelemetry.sdk.trace.sampling import _JaegerRemoteSampler

sampler = _JaegerRemoteSampler(
    service_name="order-service",
    remote_sampler_endpoint="http://jaeger:14268",
    initial_sampling_rate=0.1,
)
TracerProvider(sampler=ParentBased(root=sampler))
```

Jaeger serves per-service sampling strategies from its collector. You can change rates via the Jaeger UI or API without deploying code:

```json
{
  "service": "order-service",
  "type": "probabilistic",
  "param": 0.05
}
```

This is useful for incident response: spike in traffic → increase sampling for the troubled service via API → better trace coverage during the incident → reduce back after.

---

## Probabilistic vs. Deterministic Sampling

| Property | Probabilistic (random) | Deterministic (TraceIdRatio) |
|----------|----------------------|------------------------------|
| Distribution | Statistically uniform | Deterministic by TraceId |
| Cross-service consistency | No — different services may disagree | Yes — same decision everywhere |
| Replayability | No | Yes (same TraceId → same decision) |
| Use case | Simple cases, single service | Multi-service distributed tracing |

Always use `TraceIdRatioBased` for multi-service distributed tracing. Pure random sampling breaks traces — service A samples it, service B doesn't, you get a partial trace with missing spans.

---

## Adaptive Sampling

Not yet in the OTel spec but in the roadmap: sampling rates that adjust automatically based on throughput. Currently achieved in production by:

1. Putting the OTel Collector behind a rate limiter processor
2. Using Jaeger remote sampling with an external controller that adjusts rates
3. Using Grafana Tempo's built-in adaptive sampling

---

## Sampling Decision Hierarchy

```
SDK sampler (head-based)
    ↓
Sends spans to Collector
    ↓
Collector tail_sampling processor (evaluates full trace)
    ↓
Sends kept traces to backend
```

If the SDK samples at 10% with `TraceIdRatioBased`, only 10% of traces reach the Collector. The Collector's tail sampler then evaluates from that 10%. If you want 100% of errors at the tail sampler, you must ensure errors aren't dropped by the SDK sampler. Solution: use `AlwaysOn` at the SDK and do all sampling at the Collector — but this increases Collector load.

A common production split:
- SDK: `ParentBased(AlwaysOn)` — record everything, let the Collector decide
- Collector: tail sampling with error=100%, slow=100%, rest=1%
- This keeps SDK overhead low (SDK still creates spans but Collector drops most)

Actually, the SDK overhead is in span creation, not export — if the SDK creates spans, it uses memory and CPU regardless of whether they're exported. For very high-throughput services, use `TraceIdRatioBased(0.1)` at the SDK so spans aren't even created for 90% of traces.

---

## Debugging Sampling

| Symptom | Likely cause | Fix |
|---------|-------------|-----|
| Error traces not appearing in backend despite errors occurring | Head-based sampling dropped the trace before the error was known | Switch to tail sampling at the Collector with a `status_code: ERROR` policy; keep `AlwaysOn` or high SDK rate for error-prone services |
| Partial traces (service A spans present, service B spans missing) | Services using independent random samplers instead of `ParentBased` | Configure all services with `ParentBased(TraceIdRatioBased(r))` so they respect the root span's sampling decision |
| Tail sampler missing spans from some services | Multiple Collector replicas; spans for the same trace routed to different replicas | Add a `loadbalancing` exporter in the agent layer to route by TraceId; or use the Target Allocator with consistent hashing |
| Health check spans cluttering the trace backend | No filter policy in tail sampler; SDK sampling `AlwaysOn` | Add a `string_attribute` policy with `invert_match: true` on `http.target` values `/healthz,/readyz` |
| Sampling rate change requires a full redeployment | Using `TraceIdRatioBased` hardcoded in SDK config | Switch to Jaeger remote sampling; changing the rate via API does not require pod restarts |
| `decision_wait` causing high tail sampler memory usage | `decision_wait` too long (>30s); `num_traces` too small for the traffic rate | Tune `decision_wait` to your p99 trace duration + buffer; size `num_traces` ≥ (expected RPS × decision_wait) |

### Diagnose each

```bash
# Check tail sampling decision metrics in the Collector
curl http://otel-collector:8888/metrics | grep tail_sampling

# Verify which traces are being kept vs. dropped
# Add a fileexporter before tail_sampling (agent layer) and after (gateway layer)
# Compare trace counts

# Inspect loadbalancing exporter routing
kubectl logs -n otel deploy/otel-agent | grep -i "loadbalancing\|routing"

# Verify Jaeger remote sampling config is being served
curl http://jaeger:14268/api/sampling?service=order-service
```

---

## Checkpoint

You're ready for the next module when you can, without looking anything up:

1. Explain the fundamental tension between head-based and tail-based sampling: what information each has at decision time and what that means for error trace retention.
2. State why `TraceIdRatioBased` is deterministic and explain why that property is required for multi-service distributed tracing.
3. Explain in plain language what `ParentBased(TraceIdRatioBased(0.01))` does for a root span vs. a child span receiving that root's context.
4. Describe the span colocation requirement for tail sampling; state two solutions for a multi-replica gateway Collector deployment.
5. Name three tail sampling policy types from the OTel Collector `tail_sampling` processor and state what each matches on.
6. Explain what Jaeger remote sampling enables that SDK sampling does not; describe the production incident scenario where this matters.
7. State the trade-off of using `AlwaysOn` at the SDK with all sampling delegated to the Collector.

➡ Module 08 — OTel Operator on Kubernetes: OpenTelemetryCollector CR, Target Allocator, and Prometheus CRD bridge.
