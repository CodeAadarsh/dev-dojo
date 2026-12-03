# Logs with OpenTelemetry: Correlation, OTLP Export, and Structured Logging

> **Module 04 · Course 52** — OTel's log data model is the final piece of the three-signal picture. This module covers how log records carry trace context, how the OTLP log exporter works, and what structured logging looks like in practice with OTel.

---

## Why OTel Logs Are Different

Traditional logging (stdout → Fluentd → Elasticsearch) produces logs that are disconnected from traces and metrics. When an alert fires on a metric, you search logs by time range, then search traces separately, then try to correlate manually — a process that takes minutes in production incidents.

OTel's log model solves this by making `trace_id` and `span_id` first-class fields in every log record. When a log is written inside an active span, these fields are automatically populated. The result: a Grafana dashboard can link from a histogram spike → the trace → the exact log line from that request.

---

## The OTel Log Data Model

An OTel log record has:

| Field | Type | Description |
|-------|------|-------------|
| `Timestamp` | timestamp | When the event occurred |
| `ObservedTimestamp` | timestamp | When the log was received by the pipeline |
| `SeverityNumber` | int | 1–24 (TRACE, DEBUG, INFO, WARN, ERROR, FATAL) |
| `SeverityText` | string | "INFO", "ERROR", etc. |
| `Body` | any | The log message |
| `Resource` | attributes | Same Resource as traces — service.name, k8s.pod.name, etc. |
| `Attributes` | attributes | Per-record metadata |
| `TraceId` | 16 bytes | The trace ID of the active trace (zero if none) |
| `SpanId` | 8 bytes | The span ID of the active span (zero if none) |
| `TraceFlags` | 1 byte | The trace flags |

The `TraceId` and `SpanId` fields are what makes log correlation possible.

---

## Bridge Approach vs. Native OTel Logging

There are two ways to get logs into OTel:

### Bridge Approach (Most Common)

Your application uses its existing logging library (log4j2, logback, Python's `logging`, Go's `slog`, Node.js `pino`). An OTel *bridge* appender/handler reads log records from the existing library and forwards them to the OTel LoggerProvider.

The bridge automatically reads `trace_id` and `span_id` from the current context and injects them.

**Java (log4j2 bridge):**
```xml
<!-- pom.xml -->
<dependency>
    <groupId>io.opentelemetry.instrumentation</groupId>
    <artifactId>opentelemetry-log4j-appender-2.17</artifactId>
</dependency>
```

```xml
<!-- log4j2.xml -->
<OpenTelemetry name="OpenTelemetryAppender"/>
```

After this, every `logger.info("order processed")` written inside a span will have `trace_id` and `span_id` in its OTel export.

**Python bridge:**
```python
from opentelemetry.instrumentation.logging import LoggingInstrumentor
LoggingInstrumentor().instrument(set_logging_format=True)
```

This patches Python's `logging` module to inject `otelTraceID`, `otelSpanID`, and `otelServiceName` into every log record's format.

### Native OTel Logging API

You can use the OTel Logger API directly:

```python
from opentelemetry import _logs
logger = _logs.get_logger("order-service")
logger.emit(LogRecord(
    body="Order processed",
    severity_number=SeverityNumber.INFO,
    attributes={"order.id": "12345"},
))
```

The Logger API automatically reads `trace_id` and `span_id` from the current context. The bridge approach is preferred for existing apps because it doesn't require changing log call sites.

---

## OTLP Log Exporter Configuration

The OTLP log exporter sends log records to an OTel Collector or backend over gRPC/HTTP.

**Python:**
```python
from opentelemetry.sdk._logs import LoggerProvider
from opentelemetry.sdk._logs.export import BatchLogRecordProcessor
from opentelemetry.exporter.otlp.proto.grpc._log_exporter import OTLPLogExporter

logger_provider = LoggerProvider(resource=resource)
logger_provider.add_log_record_processor(
    BatchLogRecordProcessor(OTLPLogExporter(endpoint="http://otel-collector:4317"))
)
set_logger_provider(logger_provider)
```

**Go:**
```go
exporter, _ := otlploggrpc.New(ctx,
    otlploggrpc.WithEndpoint("otel-collector:4317"),
    otlploggrpc.WithInsecure(),
)
processor := sdklog.NewBatchProcessor(exporter)
provider := sdklog.NewLoggerProvider(
    sdklog.WithProcessor(processor),
    sdklog.WithResource(res),
)
global.SetLoggerProvider(provider)
```

**Environment variable configuration (agent/operator-injected):**
```
OTEL_LOGS_EXPORTER=otlp
OTEL_EXPORTER_OTLP_ENDPOINT=http://otel-collector:4317
OTEL_EXPORTER_OTLP_LOGS_ENDPOINT=http://otel-collector:4318/v1/logs
```

---

## Structured Log Fields and OTel Attributes

OTel log records support arbitrary attributes. These become indexed fields in Loki, Elasticsearch, and other backends.

The semantic conventions define standard attribute names for logs:

| Attribute | Description |
|-----------|-------------|
| `log.iostream` | `stdout` or `stderr` |
| `log.file.name` | Filename of the log source |
| `exception.type` | Exception class name |
| `exception.message` | Exception message |
| `exception.stacktrace` | Full stack trace |
| `code.function` | Function/method name |
| `code.filepath` | Source file path |
| `code.lineno` | Source line number |

The `exception.*` attributes are especially important — the OTel SDK's `span.recordException(e)` method automatically captures these on the span, and the log bridge can inject them too.

---

## Correlating Logs, Traces, and Metrics in Grafana

With OTel-correlated logs, the Grafana explore workflow becomes:

1. **Alert fires** on `http_server_request_duration_seconds p99 > 500ms`
2. **Exemplar drill-down**: click a scatter dot on the histogram → opens Trace `4bf92f...` in Tempo
3. **Trace → logs**: in the trace view, click "Related logs" → Grafana queries Loki with `{trace_id="4bf92f..."}`
4. **Exact log line**: see the `ERROR: database connection timeout` log that caused the latency

This zero-click correlation requires:
- OTel SDK writing `trace_id` to log records
- Loki receiving logs via OTLP or via FluentBit/Promtail with trace_id extraction
- Grafana data source links configured: Loki → Tempo (using `trace_id`), Tempo → Loki

---

## The OTel Collector as a Log Aggregator

The Collector can receive logs via:

| Receiver | Input |
|----------|-------|
| `otlpreceiver` | OTLP from SDK |
| `filelogreceiver` | Tailing log files |
| `journaldreceiver` | systemd journal |
| `k8seventsreceiver` | Kubernetes events |
| `dockerlogsreceiver` | Docker container stdout |
| `fluentforwardreceiver` | FluentBit/Fluentd forward protocol |

For Kubernetes, the most common pattern is:
1. App writes JSON to stdout
2. FluentBit DaemonSet reads from `/var/log/containers/`
3. FluentBit forwards to OTel Collector's `fluentforwardreceiver`
4. Collector enriches with K8s metadata, adds `trace_id` parsing, exports to Loki via `lokiexporter`

---

## Common Logging Pitfalls with OTel

**Pitfall 1: trace_id not populated on async logs**
If a background goroutine/thread logs without the request context, `trace_id` will be zeros. Always thread context through async paths.

**Pitfall 2: Log level filtering before the bridge**
If your log framework is set to `WARN` level and the bridge only sees WARN+ records, all INFO/DEBUG trace-correlated logs are invisible in OTel. Consider emitting ERROR spans to OTel regardless of log level.

**Pitfall 3: Cardinality in log attributes**
Adding `user_id` as a log attribute is fine for Elasticsearch but can explode Loki label cardinality if the same attribute is used as a Loki label. Use Loki's `structured_metadata` for high-cardinality fields.

**Pitfall 4: Clock skew between log timestamp and trace timestamp**
Logs use the server's local clock; traces may use a different source. If clocks are skewed by more than a few seconds, log correlation in Grafana will show logs that appear *after* the trace ended. Use NTP/chrony consistently.

---

## Debugging OTel Logs

| Symptom | Likely cause | Fix |
|---------|-------------|-----|
| `trace_id` is all zeros in log records | Log was written outside an active span, or bridge not installed | Ensure the OTel log bridge appender is configured; verify logs are written inside a span context (not in background threads without propagated context) |
| Logs not appearing in Loki after OTLP export | Collector `lokiexporter` misconfigured or Loki endpoint unreachable | Check Collector logs for export errors; verify `OTEL_LOGS_EXPORTER=otlp` is set and endpoint is correct; use `debugexporter` to confirm logs reach the Collector |
| Grafana "Related logs" shows nothing for a trace | `trace_id` field not indexed as a label in Loki; Tempo→Loki derived field not configured | Configure the Tempo→Loki derived field in Grafana using `trace_id`; ensure Loki receives `trace_id` as a stream label or structured metadata |
| Logs appear *after* the trace ended in Grafana | Clock skew between application host and Loki ingest | Verify NTP/chrony synchronization; check `ObservedTimestamp` vs `Timestamp` difference; ensure consistent time source across all pods |
| INFO logs missing from OTel export (only WARN+) | Log framework configured at WARN level; bridge only sees what the framework lets through | Temporarily lower log level to DEBUG to confirm bridge works; consider emitting all error spans to OTel regardless of log level |
| Loki label cardinality explosion | High-cardinality attribute (e.g., `user_id`) added as a Loki label | Use Loki's `structured_metadata` for high-cardinality fields; only index low-cardinality fields as labels |

### Diagnose each

```bash
# Verify trace_id is being injected (Python example)
# After LoggingInstrumentor().instrument():
# log output should include otelTraceID=<trace_id>
python -c "
import logging
from opentelemetry.instrumentation.logging import LoggingInstrumentor
LoggingInstrumentor().instrument(set_logging_format=True)
logging.basicConfig(format='%(otelTraceID)s %(message)s')
logging.info('test message')
"

# Check OTel Collector log pipeline
kubectl logs -n otel deploy/otel-collector | grep -iE "log|loki|error"

# Query Loki by trace_id directly
curl -G http://loki:3100/loki/api/v1/query_range \
  --data-urlencode 'query={trace_id="4bf92f3577b34da6a3ce929d0e0e4736"}' \
  --data-urlencode 'start=1700000000000000000'
```

---

## Checkpoint

You're ready for the next module when you can, without looking anything up:

1. Name the two OTel log record fields that enable trace correlation and state exactly what each stores.
2. Explain the bridge approach: what does the log4j2 or logback bridge do so application code does not have to?
3. State the difference between `Timestamp` and `ObservedTimestamp` in the OTel log data model.
4. Explain what `LoggingInstrumentor().instrument()` does in Python and what it injects into each log record.
5. Describe the full Grafana correlation workflow from a p99 latency alert to the exact log line, naming each tool and data source involved.
6. State why adding `user_id` as a Loki label is dangerous; name the alternative mechanism Loki provides for high-cardinality fields.
7. Name two OTel Collector log receivers and state what input source each reads from.

➡ Module 05 — OTel Collector: pipeline architecture, processors, and agent vs. gateway patterns.
