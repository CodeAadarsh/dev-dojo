# Solution: Exemplar Linking

## Root Cause

Two independent settings must be enabled for the exemplar chain to work:

1. **OTel Collector** — `send_exemplars: true` in the Prometheus exporter
2. **Prometheus** — `enable_exemplar_storage: true` in the scrape job

## Fix 1: OTel Collector ConfigMap

```bash
kubectl edit configmap otel-collector-exemplar-config -n dojo-otel
```

Final correct config.yaml:
```yaml
receivers:
  otlp:
    protocols:
      grpc:
        endpoint: 0.0.0.0:4317
      http:
        endpoint: 0.0.0.0:4318

processors:
  transform:
    metric_statements:
      - context: metric
        statements: []
  batch:
    timeout: 1s
    send_batch_size: 512

exporters:
  prometheus:
    endpoint: "0.0.0.0:8889"
    namespace: dojo
    send_exemplars: true
    resource_to_telemetry_conversion:
      enabled: true

service:
  pipelines:
    metrics:
      receivers: [otlp]
      processors: [transform, batch]
      exporters: [prometheus]
```

## Fix 2: Prometheus Scrape ConfigMap

```bash
kubectl edit configmap prometheus-scrape-config -n dojo-otel
```

Final correct prometheus.yml:
```yaml
global:
  scrape_interval: 15s

scrape_configs:
  - job_name: otel-collector
    static_configs:
      - targets: ['otel-collector-svc:8889']
    enable_exemplar_storage: true
    metric_relabel_configs:
      - source_labels: [__name__]
        regex: dojo_.*
        action: keep
```

## Restart the Collector

After editing, restart the Collector pod so it picks up the new ConfigMap:
```bash
kubectl rollout restart deployment/otel-collector-exemplar -n dojo-otel
```
