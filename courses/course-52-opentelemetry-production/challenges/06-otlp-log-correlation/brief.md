# Challenge 06: OTLP Log Correlation

## Scenario

A payment service is running in `dojo-otel`. It writes structured JSON logs to stdout but the logs do not include `trace_id` or `span_id`. Without these fields, there is no way to jump from a log entry to its trace in Grafana Tempo.

The app reads its configuration from the `log-app-config` ConfigMap. One field controls whether trace context is included in log records.

## Setup

```bash
bash setup.sh
```

## Your Task

1. Inspect the `log-app-config` ConfigMap:

```bash
kubectl get configmap log-app-config -n dojo-otel -o yaml
```

Notice `include_trace_id: "false"`.

2. Enable trace ID injection by setting it to `"true"`:

```bash
kubectl edit configmap log-app-config -n dojo-otel
# Change: include_trace_id: "false"
# To:     include_trace_id: "true"
```

3. Wait ~20 seconds for the pod to pick up the change.

4. Verify the log-correlation-result ConfigMap has updated:

```bash
kubectl get configmap log-correlation-result -n dojo-otel -o jsonpath='{.data}'
```

5. Run the verifier:

```bash
bash verify.sh
```

## Background

In production, the OTel bridge approach (Module 04) handles this automatically — when a log is written inside an active span, the bridge injects `trace_id` and `span_id` without any code changes. This challenge models the config-driven equivalent: a toggle that enables trace context in log records.

The resulting log format:
```json
{
  "timestamp": "2026-11-30T12:00:00Z",
  "level": "INFO",
  "service": "payment-service",
  "trace_id": "4bf92f3577b34da6a3ce929d0e0e4736",
  "span_id": "00f067aa0ba902b7",
  "message": "payment processed"
}
```

With this format in Loki, a Grafana dashboard can query `{service="payment-service"} | json | trace_id != ""` and display a "Go to Tempo" button on every log line.
