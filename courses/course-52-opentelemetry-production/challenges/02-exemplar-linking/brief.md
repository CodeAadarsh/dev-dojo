# Challenge 02: Exemplar Linking

## Scenario

An OTel Collector is deployed in `dojo-otel` with a Prometheus exporter pipeline. Two configuration mistakes prevent exemplar linking from working:

1. The Collector's Prometheus exporter is missing `send_exemplars: true`
2. The Prometheus scrape config for the OTel Collector is missing `enable_exemplar_storage: true`

Without both settings, exemplars are silently dropped — histograms arrive in Prometheus without trace_id annotations, breaking the metrics → trace correlation path.

## Setup

```bash
bash setup.sh
```

## Your Task

Fix two ConfigMaps:

### Fix 1: OTel Collector config

```bash
kubectl edit configmap otel-collector-exemplar-config -n dojo-otel
```

In the `exporters.prometheus` section, add:
```yaml
send_exemplars: true
```

Also add a `transform` processor to ensure exemplars pass through:
```yaml
processors:
  transform:
    metric_statements:
      - context: metric
        statements: []  # passthrough — exemplars flow by default when send_exemplars: true
```

And add it to the pipeline:
```yaml
service:
  pipelines:
    metrics:
      processors: [transform, batch]
```

### Fix 2: Prometheus scrape config

```bash
kubectl edit configmap prometheus-scrape-config -n dojo-otel
```

Under the `otel-collector` scrape job, add:
```yaml
enable_exemplar_storage: true
```

## Verification

```bash
bash verify.sh
```

## Background

Exemplars are opt-in at every layer. The full chain requires:
- SDK: recording exemplars (AlwaysOn exemplar filter, or TraceIdRatioBased when a sampled span is active)
- OTel Collector: `send_exemplars: true` in the Prometheus exporter
- Prometheus: `enable_exemplar_storage: true` in the scrape job
- Grafana: exemplars enabled on the Prometheus data source
