# Solution: OTLP Log Correlation

## Fix

```bash
kubectl edit configmap log-app-config -n dojo-otel
```

Change:
```yaml
data:
  include_trace_id: "false"
```

To:
```yaml
data:
  include_trace_id: "true"
```

## Verify

After ~20 seconds:
```bash
kubectl get configmap log-correlation-result -n dojo-otel -o jsonpath='{.data}'
# {"has_trace_id":"true","sample_trace_id":"4bf92f3577b34da6a3ce929d0e0e4736"}
```

## Production Implementation

In a real service using the OTel SDK, this is handled automatically by the log bridge. For Python:

```python
from opentelemetry.instrumentation.logging import LoggingInstrumentor
LoggingInstrumentor().instrument(set_logging_format=True)
# Every log.info() inside an active span now includes otelTraceID and otelSpanID
```

For Java with log4j2:
```xml
<!-- log4j2.xml -->
<PatternLayout pattern="%d{ISO8601} %p %c{1} [trace_id=%X{trace_id} span_id=%X{span_id}] %m%n"/>
```

The OTel Java agent automatically populates MDC keys `trace_id` and `span_id` when inside a sampled span.

## Grafana Loki Integration

Once logs have `trace_id`, configure the Loki data source in Grafana with a derived field:

```
Name: TraceID
Regex: "trace_id":"([a-f0-9]{32})"
URL: ${__value.raw}
Internal link: Tempo (select your Tempo data source)
```

This adds a clickable "Go to Tempo" link on every log line that has a trace_id.
