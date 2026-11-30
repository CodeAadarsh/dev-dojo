# Solution: Tail Sampling Processor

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
  memory_limiter:
    check_interval: 1s
    limit_mib: 300
  tail_sampling:
    decision_wait: 10s
    num_traces: 50000
    expected_new_traces_per_sec: 100
    policies:
      - name: errors-policy
        type: status_code
        status_code:
          status_codes: [ERROR]
      - name: success-probabilistic
        type: probabilistic
        probabilistic:
          sampling_percentage: 10
  batch:
    timeout: 1s
    send_batch_size: 512

exporters:
  debug:
    verbosity: basic

service:
  pipelines:
    traces:
      receivers: [otlp]
      processors: [memory_limiter, tail_sampling, batch]
      exporters: [debug]
```

## Apply and Restart

```bash
kubectl edit configmap otel-collector-tailsampling-config -n dojo-otel
# paste the config above

kubectl rollout restart deployment/otel-collector-tailsampling -n dojo-otel
kubectl rollout status deployment/otel-collector-tailsampling -n dojo-otel
```

## Why This Policy Order Works

Policy evaluation in `tail_sampling` without a `composite` wrapper: the processor evaluates all policies and uses the **first one that returns `sample`**. So:

- An error trace: `errors-policy` returns `sample` → trace is kept regardless of `success-probabilistic`
- A success trace: `errors-policy` returns `not_sample` → `success-probabilistic` runs → 10% chance of keeping

This gives you: 100% error coverage + 10% success sampling.

## Production Tuning

```yaml
tail_sampling:
  decision_wait: 10s          # Increase if your traces span longer than 10s
  num_traces: 100000          # In-memory trace buffer — tune to your traffic
  expected_new_traces_per_sec: 1000
  policies:
    - name: errors-policy
      type: status_code
      status_code:
        status_codes: [ERROR]
    - name: slow-traces
      type: latency
      latency:
        threshold_ms: 2000    # Also keep all traces slower than 2s
    - name: success-low-rate
      type: probabilistic
      probabilistic:
        sampling_percentage: 1  # 1% in production, not 10%
```
