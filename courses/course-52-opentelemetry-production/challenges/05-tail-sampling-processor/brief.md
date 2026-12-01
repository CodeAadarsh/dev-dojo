# Challenge 05: Tail Sampling Processor

## Scenario

An OTel Collector is deployed in `dojo-otel` with a basic trace pipeline but no tail sampling. The Collector is processing all traces regardless of status — wasting storage on healthy traces while risking missing error details if storage fills up.

Your task: add a `tail_sampling` processor that keeps **100% of ERROR traces** and **10% of success traces**.

## Setup

```bash
bash setup.sh
```

## Your Task

Edit the ConfigMap:

```bash
kubectl edit configmap otel-collector-tailsampling-config -n dojo-otel
```

Add the `tail_sampling` processor under `processors:`:

```yaml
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
```

And update the pipeline to include it (**after** `memory_limiter`, **before** `batch`):

```yaml
service:
  pipelines:
    traces:
      receivers: [otlp]
      processors: [memory_limiter, tail_sampling, batch]
      exporters: [debug]
```

Then restart the Collector:

```bash
kubectl rollout restart deployment/otel-collector-tailsampling -n dojo-otel
kubectl rollout status deployment/otel-collector-tailsampling -n dojo-otel
```

## Verification

```bash
bash verify.sh
```

## Background

The `tail_sampling` processor buffers spans for `decision_wait` seconds, assembling the full trace before making a sampling decision. Policies are evaluated in order:

1. `errors-policy`: if any span in the trace has `status=ERROR`, keep the entire trace
2. `success-probabilistic`: for all other traces, keep 10%

The order of policies matters — the first matching policy wins by default. With `composite` policy type you can assign weights; with the simple list, the first policy that matches makes the decision.

**Important:** `tail_sampling` requires all spans of a trace to arrive at the same Collector instance. In a multi-replica gateway, use the `loadbalancing` exporter in the agent layer to route spans by TraceId.
