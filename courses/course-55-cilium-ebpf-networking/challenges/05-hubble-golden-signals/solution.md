# Solution — Hubble Metrics for Golden Signals

## Explanation

Cilium's Hubble exports Prometheus metrics for each flow type. The `hubble-metrics` key in the `cilium-config` ConfigMap controls which metrics are enabled and how they're labeled.

Each metric string is a metric type name optionally followed by semicolon-separated parameters:
- `sourceContext` / `destinationContext`: controls what label value represents source/dest (pod-short, workload-name, namespace, etc.)
- `labelsContext`: which Kubernetes metadata labels to include on the metric
- `exemplars=true`: attach OpenTelemetry trace IDs as exemplars (requires OTLP tracing)
- `ignoreAAAA`: for DNS, ignore AAAA (IPv6) query events

## Patch Command

```bash
kubectl patch configmap cilium-config -n kube-system --type merge -p '{
  "data": {
    "hubble-metrics": "dns:query;ignoreAAAA\ndrop:sourceContext=pod-short;destinationContext=pod-short\nhttp:sourceContext=workload-name;destinationContext=workload-name;labelsContext=source_namespace,destination_namespace\nhttpV2:exemplars=true;labelsContext=source_ip,source_namespace,source_workload,destination_ip,destination_namespace,destination_workload,traffic_direction"
  }
}'
```

## Resulting Prometheus Metrics

After restarting the DaemonSet:

```bash
kubectl rollout restart ds/cilium -n kube-system

# Verify metrics are exposed
kubectl -n kube-system port-forward ds/cilium 9962:9962 &
curl -s localhost:9962/metrics | grep hubble_http
```

**Available metrics:**

```
# Request rate
hubble_http_requests_total{source_workload="frontend", destination_workload="backend", ...}

# Error rate (filter by status_code)
hubble_http_requests_total{status_code="500", ...}

# Latency histogram
hubble_http_request_duration_seconds_bucket{le="0.005", ...}
hubble_http_request_duration_seconds_sum{...}
hubble_http_request_duration_seconds_count{...}

# Drop rate
hubble_drop_total{reason="POLICY_DENIED", source="frontend-pod", destination="backend-pod"}

# DNS query rate
hubble_dns_queries_total{rcode="No Error", ips_returned="1"}
```

## PromQL for Golden Signals

```promql
# Traffic (5m request rate by destination workload)
sum by (destination_workload) (
  rate(hubble_http_requests_total[5m])
)

# Error rate (% of 5xx in past 5m)
sum(rate(hubble_http_requests_total{status_code=~"5.."}[5m]))
  /
sum(rate(hubble_http_requests_total[5m]))

# P99 latency for backend service
histogram_quantile(0.99,
  sum by (le) (
    rate(hubble_http_request_duration_seconds_bucket{destination_workload="backend"}[5m])
  )
)

# Policy-denied drop rate (saturation indicator)
sum by (source, destination) (
  rate(hubble_drop_total{reason="POLICY_DENIED"}[5m])
)
```
