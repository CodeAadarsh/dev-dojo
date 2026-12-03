# Metrics Instruments: Counter, Gauge, Histogram, ExponentialHistogram, and Exemplars

> **Module 03 · Course 52** — OTel's metrics API defines six instrument types with precise semantics. Choosing the wrong instrument produces misleading data or breaks aggregation. This module covers each type, when to use it, and how exemplars link your metrics histograms to specific traces.

---

## Why Instrument Types Matter

In Prometheus, every metric is one of four types: Counter, Gauge, Summary, Histogram. OTel has six instruments but maps to a richer semantic model. The difference matters because:

- OTel can produce Prometheus metrics, OpenMetrics, OTLP metrics, StatsD, and more from the same SDK calls
- Different instrument types aggregate differently under different temporality (cumulative vs. delta)
- Some instruments are only meaningful at certain aggregation granularities

---

## The Six Instruments

### Counter

A monotonically increasing value. Can only go up (or be reset to zero on process restart).

```python
meter = get_meter("order-service")
request_counter = meter.create_counter(
    "http.server.request.count",
    unit="{request}",
    description="Total HTTP requests received",
)
request_counter.add(1, {"http.method": "GET", "http.route": "/api/orders"})
```

Use for: request counts, bytes transferred, errors, completed tasks.

**Never** use Counter for things that can go down (active connections, queue depth, memory).

### UpDownCounter

Can increase or decrease. Models quantities where net change is meaningful.

```python
active_connections = meter.create_up_down_counter(
    "http.server.active_requests",
    unit="{request}",
)
active_connections.add(1, attrs)   # on request start
active_connections.add(-1, attrs)  # on request end
```

Use for: active connections, items in a queue, in-flight requests.

The Prometheus equivalent is a Gauge, but the semantic distinction tells exporters how to aggregate across time (sum delta changes vs. take last value).

### Gauge

An asynchronous instrument that reports a point-in-time value via a callback. The callback is called on each collection cycle.

```python
def observe_memory(options):
    options.observe(get_process_memory_mb(), {"host": socket.gethostname()})

meter.create_observable_gauge(
    "process.memory.usage",
    callbacks=[observe_memory],
    unit="MBy",
)
```

Use for: CPU temperature, memory usage, disk usage, JVM heap size — values that you *read*, not accumulate.

The key difference from UpDownCounter: Gauge has no meaningful "sum" across collection cycles. UpDownCounter tracks net changes; Gauge tracks current state.

### Histogram

Records the distribution of measurements — optimized for latency and request size. Internally aggregates measurements into configurable buckets, tracking count, sum, and min/max per bucket boundary.

```python
request_duration = meter.create_histogram(
    "http.server.request.duration",
    unit="s",
    description="HTTP request latency",
)
request_duration.record(0.023, {"http.method": "GET", "http.route": "/api/orders"})
```

The SDK automatically aggregates into bucket counts. Default explicit buckets for latency: `[0, 5ms, 10ms, 25ms, 50ms, 75ms, 100ms, 250ms, 500ms, 750ms, 1s, 2.5s, 5s, 7.5s, 10s]`.

Semantic conventions define recommended bucket boundaries per instrument (e.g., `http.server.request.duration` uses the HTTP duration advisory buckets from the semconv spec).

### ExponentialHistogram

An improvement over Histogram that uses exponentially-scaled bucket boundaries instead of fixed ones. Advantages:
- Higher resolution at all scales (a 1ms measurement and a 10s measurement both get good resolution)
- No need to pre-configure bucket boundaries
- Better compression via scale parameter
- Base is `2^(2^-scale)` — at scale 20, buckets are extremely fine-grained

```python
# Configured at the SDK level, not the instrument level
view = View(
    instrument_type=Histogram,
    aggregation=ExplicitBucketHistogramAggregation(),
)
# Or use ExponentialBucketHistogramAggregation() for auto-scaling
```

Jaeger and Grafana Tempo natively support ExponentialHistogram. Prometheus requires conversion to explicit buckets on export (the OTel Collector's `transform` processor handles this).

### ObservableCounter / ObservableUpDownCounter

Asynchronous variants of Counter and UpDownCounter. Use when the value comes from an external source queried periodically (OS metrics, JVM garbage collection counts, database cursors).

```python
meter.create_observable_counter(
    "process.cpu.time",
    callbacks=[lambda options: options.observe(get_cpu_time())],
    unit="s",
)
```

---

## Temporality: Cumulative vs. Delta

This is the most confusing aspect of OTel metrics for engineers coming from Prometheus.

**Cumulative temporality**: Each data point reports the value since the process started. A Counter reporting 1000 requests means 1000 total since start.

**Delta temporality**: Each data point reports the value since the last collection. A Counter reporting 50 requests means 50 in the last scrape interval.

Prometheus uses cumulative. StatsD uses delta. OTel supports both.

The `MetricReader` configuration controls temporality:
```python
# Cumulative (Prometheus-compatible)
reader = PeriodicExportingMetricReader(exporter, preferred_temporality={
    Counter: AggregationTemporality.CUMULATIVE,
    Histogram: AggregationTemporality.CUMULATIVE,
})
```

The OTel Collector's `prometheusexporter` automatically converts delta to cumulative if needed.

---

## Exemplars: Linking Metrics to Traces

An **exemplar** is a sampled data point attached to a histogram bucket that carries a trace context — specifically the `trace_id` and `span_id` of the request that produced that measurement.

```
http_server_request_duration_seconds_bucket{le="0.1", route="/api/orders"} 42 # {trace_id="4bf92f3577b34da6a3ce929d0e0e4736", span_id="00f067aa0ba902b7"} 0.087
```

This means: 42 requests completed in under 100ms. One of them (at 87ms) corresponds to trace `4bf92f...`, span `00f067...`. Click the trace ID in Grafana → jump directly to the trace that represents the p95 latency.

### How Exemplars Work

1. When a histogram records a measurement, the SDK checks if the current context has an active sampled span
2. If yes, the measurement is stored as an exemplar in the matching bucket with the span context attached
3. When exported to Prometheus, exemplars appear as `# {...}` annotations on `_bucket` lines

### SDK Configuration for Exemplars

```python
# Java example (exemplars enabled by default when a sampled span is active)
# Python
from opentelemetry.sdk.metrics import MeterProvider
from opentelemetry.sdk.metrics.export import AlwaysOnExemplarFilter

provider = MeterProvider(exemplar_filter=AlwaysOnExemplarFilter())

# Go
mp := sdkmetric.NewMeterProvider(
    sdkmetric.WithExemplarFilter(sdkmetric.AlwaysOnExemplarFilter),
)
```

### Collector-Side Exemplar Processing

The OTel Collector's `transform` processor can pass exemplars through. The `prometheusexporter` must have `add_metric_suffixes: true` and the Prometheus scrape config must have `exemplar_scrape_enabled: true` (Prometheus 2.43+):

```yaml
# prometheus.yaml
scrape_configs:
  - job_name: otel-collector
    static_configs:
      - targets: ['otel-collector:8889']
    enable_exemplar_storage: true
```

### Grafana Exemplar Visualization

In Grafana, enable exemplars on a Prometheus data source:
- Data Source → settings → enable exemplars
- In a panel using `histogram_quantile`, click the scatter dots overlaid on the graph → opens the trace in Tempo

This is the operational superpower: a p99 latency spike in your SLO dashboard is a single click away from the exact trace that produced it.

---

## Instrument Selection Cheat Sheet

| What you're measuring | Instrument |
|-----------------------|-----------|
| Total requests served | Counter |
| Total bytes sent | Counter |
| Active DB connections | UpDownCounter |
| Items in Kafka lag | UpDownCounter |
| CPU usage % (polled) | ObservableGauge |
| JVM heap used (polled) | ObservableGauge |
| Request latency distribution | Histogram |
| Request body size distribution | Histogram |
| Fine-grained latency (auto-buckets) | ExponentialHistogram |
| GC collection count (polled) | ObservableCounter |

---

## Debugging OTel Metrics

| Symptom | Likely cause | Fix |
|---------|-------------|-----|
| Counter always shows 0 in Prometheus | Metric not being `add()`-ed; SDK not configured; wrong temporality | Add `debugexporter` to Collector pipeline; confirm `Counter.add()` is being called; check SDK's MetricReader is a `PeriodicExportingMetricReader` |
| Gauge shows stale / constant value | Observable callback only fires on collection; callback has a bug or never updates | Confirm the callback is registered correctly; add logging inside the callback to verify it runs every collection cycle |
| Histogram buckets all empty except the last (`+Inf`) | Measurement values far larger than configured bucket boundaries | Reconfigure bucket boundaries to match your latency range; use `ExponentialBucketHistogramAggregation` for auto-scaling |
| Exemplars not appearing in Prometheus scrape output | `enable_exemplar_storage: true` not set in Prometheus; Prometheus version < 2.43 | Add `enable_exemplar_storage: true` to the Prometheus scrape config for the OTel Collector target; upgrade Prometheus |
| UpDownCounter reporting unexpected negative values | `add(-1)` called more times than `add(1)`; connection/item lifecycle not balanced | Audit the lifecycle events; ensure every `add(1)` has a corresponding `add(-1)` and that they can't miss each other on exception |
| High-cardinality attribute causing Prometheus OOM | Adding `user_id` or `request_id` as a metric attribute | Never add unbounded-cardinality attributes to metrics; limit to low-cardinality dimensions like `method`, `route`, `status_code` |
| Delta metric showing wrong rate in Prometheus dashboard | Prometheus expects cumulative temporality; SDK configured for delta | Set `preferred_temporality=CUMULATIVE` in the MetricReader for Prometheus export, or use the Collector's `cumulativetodelta` processor in reverse |

### Diagnose each

```bash
# Check what the Collector is actually exporting (add temporarily)
# In Collector config:
#   exporters:
#     debug:
#       verbosity: detailed
#   service.pipelines.metrics.exporters: [debug, prometheus]

# Check Prometheus scrape metrics directly
curl http://otel-collector:8889/metrics | grep "http_server_request"

# Verify exemplars in Prometheus scrape output
curl http://otel-collector:8889/metrics | grep "# {"

# Check Collector's own metric: items exported vs. failed
curl http://otel-collector:8888/metrics | grep "otelcol_exporter"
```

---

## Checkpoint

You're ready for the next module when you can, without looking anything up:

1. Name all six OTel instrument types and classify each as synchronous or asynchronous.
2. Explain the difference between Counter and UpDownCounter with a one-sentence use case for each.
3. State what a Gauge's observable callback does and name two real metrics you would model as an ObservableGauge.
4. Explain cumulative vs. delta temporality: which does Prometheus expect, and how does the OTel Collector handle the conversion?
5. Describe what an Exemplar is, where it appears in the Prometheus scrape output, and what it enables in a Grafana dashboard.
6. State the key difference between Histogram and ExponentialHistogram; name one scenario where the exponential variant gives meaningfully better results.
7. Name two instrument types you would never use for active database connection count and explain why each is wrong.

➡ Module 04 — Logs with OpenTelemetry: correlation, OTLP export, and structured logging.
