# Challenge 03: Collector Pipeline Fanout

## Scenario

An OTel Collector is deployed with a single `traces` pipeline that sends everything to one exporter. In production, you need to route error spans to a dedicated high-priority exporter (e.g., a Jaeger backend for SRE alerting) while still sending all traces to the main backend.

The `otel-collector-fanout-config` ConfigMap has TODO comments showing what needs to be added.

## Setup

```bash
bash setup.sh
```

## Your Task

Edit the Collector config to implement a fanout pipeline:

```bash
kubectl edit configmap otel-collector-fanout-config -n dojo-otel
```

Add these three things:

### 1. Filter Processor

```yaml
processors:
  filter/errors:
    error_mode: ignore
    traces:
      span:
        - 'status.code != STATUS_CODE_ERROR'
  batch:
    timeout: 1s
```

This filter *drops* spans where status is NOT ERROR — meaning only ERROR spans pass through.

### 2. Second Exporter

```yaml
exporters:
  debug:
    verbosity: basic
  debug/errors:
    verbosity: detailed
```

### 3. Second Pipeline

```yaml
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

After editing, restart the Collector:
```bash
kubectl rollout restart deployment/otel-collector-fanout -n dojo-otel
```

## Verification

```bash
bash verify.sh
```

## Background

The OTel Collector's pipeline naming convention allows multiple pipelines of the same signal type using `/name` suffixes: `traces`, `traces/errors`, `metrics/high-priority`, etc. Each pipeline is independent — same receiver can feed multiple pipelines.

This fanout pattern is the production foundation for:
- Routing errors to PagerDuty-triggering backends
- Sending sampled traces to cheap storage, unsampled to dev/null
- Sending compliance-relevant spans to audit storage
