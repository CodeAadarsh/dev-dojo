# OTel Collector: Receivers, Processors, Exporters, and Pipeline Architecture

> **Module 05 · Course 52** — The OpenTelemetry Collector is a standalone binary that sits between your instrumented applications and your observability backends. This module covers every component type in the Collector and explains why running it as an agent vs. gateway changes your architecture significantly.

---

## What the Collector Is

The OTel Collector is a configurable data pipeline. It:
- **Receives** telemetry from applications (OTLP, Zipkin, Jaeger, Prometheus pull/push, FluentBit, etc.)
- **Processes** it (filters, transforms, adds attributes, batches, samples)
- **Exports** it to backends (Jaeger, Tempo, Prometheus, Loki, Elasticsearch, Datadog, etc.)

It is stateless (except for tail-sampling state) and horizontally scalable. A single Collector instance can handle ~50K spans/sec on 4 cores.

---

## Configuration Structure

```yaml
receivers:
  otlp:
    protocols:
      grpc:
        endpoint: 0.0.0.0:4317
      http:
        endpoint: 0.0.0.0:4318

processors:
  batch:
    timeout: 1s
    send_batch_size: 1024

exporters:
  otlp:
    endpoint: jaeger:4317
    tls:
      insecure: true

service:
  pipelines:
    traces:
      receivers: [otlp]
      processors: [batch]
      exporters: [otlp]
    metrics:
      receivers: [otlp]
      processors: [batch]
      exporters: [prometheusremotewrite]
    logs:
      receivers: [otlp]
      processors: [batch]
      exporters: [loki]
```

The `service.pipelines` section is what *activates* components. A receiver defined in `receivers:` but not referenced in any pipeline is not running.

---

## Receivers

Receivers listen for incoming telemetry. The `contrib` distribution includes 50+ receivers.

| Receiver | Protocol | Signal |
|----------|---------|--------|
| `otlpreceiver` | gRPC:4317, HTTP:4318 | traces, metrics, logs |
| `prometheusreceiver` | Prometheus scrape | metrics |
| `jaegerreceiver` | Jaeger Thrift/gRPC | traces |
| `zipkinreceiver` | Zipkin v2 JSON | traces |
| `filelogreceiver` | File tailing | logs |
| `k8sclusterreceiver` | K8s API | metrics (pod/node counts) |
| `kubeletstatsreceiver` | Kubelet API | metrics (CPU/mem per pod) |
| `hostmetricsreceiver` | OS metrics | metrics (CPU, disk, net) |
| `kafkareceiver` | Kafka consumer | traces, metrics, logs |

The `otlpreceiver` is the most important. Every OTel SDK speaks OTLP. Configure it and all SDKs can point here.

---

## Processors

Processors transform, filter, or enrich telemetry in-flight. They run in order within a pipeline.

### `batch`

The most important processor. Batches telemetry before export to reduce network calls:

```yaml
processors:
  batch:
    timeout: 1s           # flush every 1s even if batch isn't full
    send_batch_size: 1024 # flush when 1024 items accumulated
    send_batch_max_size: 2048
```

**Always put `batch` last in the processor chain** (just before exporters). If you put it first, later processors have to re-batch.

### `memory_limiter`

Prevents the Collector from OOMing under load by dropping data when memory exceeds a limit:

```yaml
processors:
  memory_limiter:
    check_interval: 1s
    limit_mib: 512
    spike_limit_mib: 128
```

**Always put `memory_limiter` first** in the processor chain.

### `resource`

Adds or modifies Resource attributes — the metadata attached to all telemetry from a source:

```yaml
processors:
  resource:
    attributes:
    - key: environment
      value: production
      action: upsert
    - key: host.name
      from_attribute: k8s.node.name
      action: insert
```

### `attributes`

Modifies span/metric/log attributes (not Resource attributes):

```yaml
processors:
  attributes:
    actions:
    - key: http.url
      pattern: "\\?.*"
      action: update    # strip query params from URLs
    - key: user.password
      action: delete    # scrub sensitive data
    - key: db.statement
      action: hash      # hash SQL queries for privacy
```

### `filter`

Drops telemetry that matches conditions:

```yaml
processors:
  filter:
    error_mode: ignore
    traces:
      span:
        - 'attributes["http.target"] == "/healthz"'
        - 'attributes["http.target"] == "/readyz"'
    metrics:
      metric:
        - 'name == "some.internal.metric"'
```

### `tail_sampling`

Covered in Module 07 — evaluates entire traces before deciding to sample. Requires all spans of a trace to arrive at the same Collector instance (or use the target allocator).

### `transform`

The power tool — arbitrary field-level transformations using the OpenTelemetry Transformation Language (OTTL):

```yaml
processors:
  transform:
    trace_statements:
      - context: span
        statements:
          - set(attributes["service.environment"], resource.attributes["environment"])
          - replace_all_patterns(attributes, "value", "^Bearer .*", "Bearer [REDACTED]")
    metric_statements:
      - context: datapoint
        statements:
          - convert_gauge_to_sum("cumulative", true) where metric.name == "jvm.memory"
```

---

## Exporters

Exporters serialize and send telemetry to backends. The `contrib` distribution includes 40+ exporters.

| Exporter | Target | Signal |
|----------|--------|--------|
| `otlpexporter` | Any OTLP receiver (Jaeger, Tempo, etc.) | all |
| `prometheusexporter` | Prometheus scrape endpoint | metrics |
| `prometheusremotewriteexporter` | Prometheus remote_write | metrics |
| `lokiexporter` | Grafana Loki | logs |
| `jaegerexporter` | Jaeger gRPC | traces |
| `zipkinexporter` | Zipkin | traces |
| `elasticsearchexporter` | Elasticsearch | traces, logs |
| `datadogexporter` | Datadog API | all |
| `fileexporter` | Local file (debug) | all |
| `debugexporter` | stdout (debug) | all |

### Exporter Retry and Backoff

Exporters should be configured with retry to handle transient backend failures:

```yaml
exporters:
  otlp:
    endpoint: tempo:4317
    retry_on_failure:
      enabled: true
      initial_interval: 5s
      max_interval: 30s
      max_elapsed_time: 300s
    sending_queue:
      enabled: true
      num_consumers: 10
      queue_size: 5000
```

---

## Agent vs. Gateway Deployment Pattern

This architectural decision affects scale, latency, and resource usage.

### Agent Pattern (DaemonSet)

One Collector instance per Node, deployed as a Kubernetes DaemonSet. Apps send OTLP to `localhost:4317` (or the Node IP).

```
[App Pod]  --OTLP-->  [Collector DaemonSet Pod]  --OTLP-->  [Backend]
[App Pod]  --OTLP-->  [Collector DaemonSet Pod]  --OTLP-->  [Backend]
```

Advantages:
- Low latency (loopback or same-node network)
- Collector failure only affects one node
- Can read node-level metrics (host metrics, kubelet stats)

Disadvantages:
- Each Collector is stateless — tail sampling across nodes is impossible without the target allocator
- Higher total resource usage (N collectors for N nodes)

### Gateway Pattern (Deployment)

A centralized Collector deployment (3–5 replicas behind a Service). Apps send to the Service IP.

```
[App Pod]  --OTLP-->  [K8s Service]  --OTLP-->  [Collector Deployment x3]  --OTLP-->  [Backend]
```

Advantages:
- Tail sampling works (all spans for a trace go to the same instance via the target allocator or consistent hashing)
- Easier to scale the pipeline independently of nodes
- One place to manage enrichment, filtering, and routing

Disadvantages:
- Higher latency (network hop through Service)
- Central failure point (mitigated by replicas)

### Recommended Production Setup

```
[App Pod]  --OTLP-->  [Agent DaemonSet]  --OTLP-->  [Gateway Deployment]  --OTLP-->  [Backends]
```

Agent performs: local batching, resource enrichment (k8s.pod.name, k8s.namespace.name via k8sattributes processor), memory limiting.
Gateway performs: tail sampling, fanout to multiple backends, authentication, TLS.

---

## The `k8sattributes` Processor

Critical in Kubernetes — automatically enriches all telemetry with Kubernetes metadata:

```yaml
processors:
  k8sattributes:
    auth_type: serviceAccount
    passthrough: false
    extract:
      metadata:
        - k8s.pod.name
        - k8s.pod.uid
        - k8s.deployment.name
        - k8s.namespace.name
        - k8s.node.name
        - k8s.container.name
    pod_association:
      - sources:
          - from: resource_attribute
            name: k8s.pod.ip
      - sources:
          - from: connection
```

The Collector's ServiceAccount needs `get`, `watch`, `list` on pods in the cluster.

---

## Collector Health and Observability

The Collector exposes its own metrics at `localhost:8888/metrics` (Prometheus format). Key metrics:

| Metric | Description |
|--------|-------------|
| `otelcol_processor_batch_timeout_trigger_send` | Batches sent due to timeout (not full) — indicates low throughput |
| `otelcol_exporter_sent_spans` | Successfully exported spans |
| `otelcol_exporter_send_failed_spans` | Export failures |
| `otelcol_processor_queued_retry_num_items_in_queue` | Queue depth — back-pressure indicator |
| `otelcol_process_memory_rss` | Collector's own memory usage |

Alert on `send_failed_spans > 0` sustained for > 1 minute.

---

## Debugging OTel Collector

| Symptom | Likely cause | Fix |
|---------|-------------|-----|
| Collector OOMing under spike load | No `memory_limiter` processor; queue size too large | Add `memory_limiter` as the first processor in every pipeline; set `limit_mib` to 80% of the pod's memory limit |
| Spans reaching Collector but not backend | Exporter misconfigured or backend unreachable; pipeline not wired | Check `otelcol_exporter_send_failed_spans` metric; verify the exporter is in `service.pipelines.traces.exporters`; use `debugexporter` to confirm receipt |
| Collector silently dropping spans | `sending_queue` full; backend consistently failing; no retry configured | Add `retry_on_failure` and `sending_queue` to the exporter config; monitor `otelcol_processor_queued_retry_num_items_in_queue` |
| `k8sattributes` not enriching with pod name | ServiceAccount missing RBAC for pods; `pod_association` misconfigured | Add `get,list,watch` on pods to the Collector's ClusterRole; verify the pod sends its IP in the resource attributes |
| Collector config rejected on startup | YAML syntax error or invalid processor/exporter name | Run `otelcol validate --config config.yaml` before deploying; check Collector pod events for config parse errors |
| Health check spans cluttering trace backend | `filter` processor not configured; `/healthz` endpoint instrumented | Add a `filter` processor with `traces.span: ['attributes["http.target"] == "/healthz"']`; place it before `batch` in the pipeline |
| All export failing during backend maintenance | No queue or retry; Collector drops data immediately on failure | Configure `sending_queue.enabled: true` with a large `queue_size`; set `max_elapsed_time` on `retry_on_failure` to cover the maintenance window |

### Diagnose each

```bash
# Collector self-metrics — check export success/failure
curl http://otel-collector:8888/metrics | grep -E "otelcol_exporter|otelcol_processor"

# Specifically monitor export failures
curl http://otel-collector:8888/metrics | grep "send_failed"

# Check queue depth (back-pressure indicator)
curl http://otel-collector:8888/metrics | grep "queued_retry_num_items"

# Validate Collector config without deploying
docker run --rm -v $(pwd)/config.yaml:/config.yaml \
  otel/opentelemetry-collector-contrib:0.102.0 validate --config /config.yaml
```

---

## Checkpoint

You're ready for the next module when you can, without looking anything up:

1. State what a Collector pipeline is; explain why a component defined in `receivers:` but not referenced in `service.pipelines` does nothing.
2. Name the two processors that must appear in every production pipeline and state which must be first vs. last.
3. Explain the difference between the agent (DaemonSet) and gateway (Deployment) deployment patterns; state what capability tail sampling requires.
4. State what the `k8sattributes` processor does and what RBAC permissions it requires to function.
5. Explain what `retry_on_failure` and `sending_queue` on an exporter provide and why they matter during backend maintenance windows.
6. Name the Collector's self-monitoring metrics endpoint and state which exported metric you would alert on for sustained export failures.
7. Explain what the OTTL `transform` processor enables with a use case that simpler processors like `attributes` cannot handle.
8. State why a tail-sampling Collector must run as a StatefulSet (or use the target allocator) rather than a simple Deployment.

➡ Module 06 — Auto-instrumentation: Java agent, Node.js, Python, and OTel Operator injection.
