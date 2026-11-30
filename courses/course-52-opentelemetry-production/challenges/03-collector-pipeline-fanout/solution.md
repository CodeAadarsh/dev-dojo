# Solution: Collector Pipeline Fanout

## Complete Fixed config.yaml

```yaml
receivers:
  otlp:
    protocols:
      grpc:
        endpoint: 0.0.0.0:4317
      http:
        endpoint: 0.0.0.0:4318

processors:
  filter/errors:
    error_mode: ignore
    traces:
      span:
        - 'status.code != STATUS_CODE_ERROR'
  batch:
    timeout: 1s

exporters:
  debug:
    verbosity: basic
  debug/errors:
    verbosity: detailed

service:
  pipelines:
    traces:
      receivers: [otlp]
      processors: [batch]
      exporters: [debug]
    traces/errors:
      receivers: [otlp]
      processors: [filter/errors, batch]
      exporters: [debug/errors]
```

## Apply and Restart

```bash
kubectl edit configmap otel-collector-fanout-config -n dojo-otel
# paste the config above

kubectl rollout restart deployment/otel-collector-fanout -n dojo-otel
kubectl rollout status deployment/otel-collector-fanout -n dojo-otel
```

## Understanding the Filter Condition

The OTTL condition `'status.code != STATUS_CODE_ERROR'` is a *drop condition* — spans matching it are dropped from the pipeline. So:
- Error spans: `status.code == STATUS_CODE_ERROR` → condition false → NOT dropped → pass through
- OK/Unset spans: condition true → dropped

The `error_mode: ignore` setting means OTTL evaluation errors (e.g., missing attributes) are ignored rather than failing the pipeline.

## Production Equivalent

Replace `debug/errors` with a real backend:
```yaml
exporters:
  otlp/main:
    endpoint: tempo-gateway:4317
    tls:
      insecure: true
  otlp/errors:
    endpoint: jaeger-error-sla:4317
    tls:
      insecure: true
    retry_on_failure:
      enabled: true
      max_elapsed_time: 60s
```
