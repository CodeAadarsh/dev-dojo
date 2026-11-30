# Challenge 05 — Hubble Metrics for Golden Signals

## Scenario

Your SRE team needs Prometheus metrics from Hubble to implement SLOs for the services in `dojo-cilium`. The four golden signals require:

- **Traffic (request rate)**: `hubble_http_requests_total` counter by source/destination workload
- **Errors (error rate)**: `hubble_http_requests_total{status_code=~"5.."}` — requires HTTP metric
- **Latency**: `hubble_http_request_duration_seconds` histogram
- **Drops (a proxy for saturation)**: `hubble_drop_total` counter

Currently, Hubble metrics are either disabled or missing the required metric types. You need to configure Cilium's `hubble.metrics` setting so all four metric types are enabled.

## What You'll Learn

- The `hubble.metrics` configuration format in the Cilium ConfigMap
- Which metric strings enable which Prometheus metrics
- How `labelsContext` controls cardinality of exported metrics
- The difference between `httpV2` (Cilium's HTTP metrics with exemplars) vs `http`

## Setup

```bash
bash setup.sh
```

Setup ensures the `cilium-config` ConfigMap exists in `kube-system` with a base Hubble configuration. It also deploys an HTTP service for traffic generation.

## Task

Edit the `cilium-config` ConfigMap in `kube-system` to include the following Hubble metrics configuration under the key `hubble-metrics`:

```
dns:query;ignoreAAAA
drop:sourceContext=pod-short;destinationContext=pod-short
http:sourceContext=workload-name;destinationContext=workload-name;labelsContext=source_namespace,destination_namespace
httpV2:exemplars=true;labelsContext=source_ip,source_namespace,source_workload,destination_ip,destination_namespace,destination_workload,traffic_direction
```

Each metric string must be on its own line.

## How to Edit

```bash
kubectl edit configmap cilium-config -n kube-system
# Find or add the key: hubble-metrics
# Set the value to the multi-line string above
```

Or patch it:

```bash
kubectl patch configmap cilium-config -n kube-system --type merge -p '{
  "data": {
    "hubble-metrics": "dns:query;ignoreAAAA\ndrop:sourceContext=pod-short;destinationContext=pod-short\nhttp:sourceContext=workload-name;destinationContext=workload-name;labelsContext=source_namespace,destination_namespace\nhttpV2:exemplars=true;labelsContext=source_ip,source_namespace,source_workload,destination_ip,destination_namespace,destination_workload,traffic_direction"
  }
}'
```

Then run `verify.sh`.

## Note

In production, you'd also restart the cilium DaemonSet for the new config to take effect. For this challenge, the verifier only checks the ConfigMap contents, not live Prometheus metrics.
