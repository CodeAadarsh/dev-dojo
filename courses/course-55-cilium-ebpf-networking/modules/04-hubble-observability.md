# Hubble Observability: Flows, Metrics, Golden Signals, and Relay

> **Module 04 · Course 55** — Hubble is Cilium's observability system. Because Cilium processes every packet in BPF, it can emit structured flow events at line rate without packet capture overhead. This module covers the flow model, Hubble Relay architecture, metrics export, and how to extract the four golden signals from a live cluster.

---

## Why Hubble Exists

Traditional Kubernetes observability has a gap: you can see pod CPU/memory via metrics-server, application traces via OpenTelemetry, and application logs via your log aggregator — but you cannot see *network-level* events. Which pod is talking to which? What HTTP paths are being called between services? Which connections are being dropped by network policy? 

Wireshark/tcpdump answers this question at the cost of network overhead (port mirroring) and no Kubernetes context (no pod names, no labels).

Hubble answers the same question from inside the kernel: BPF programs already process every packet, so they emit flow events to a ring buffer at zero additional cost. Hubble reads that ring buffer and adds Kubernetes metadata (pod name, namespace, labels, identity).

---

## The Flow Event Model

Every connection direction change generates a Hubble flow. For a simple HTTP GET:

```
time: 2026-11-30T10:00:00.001Z  
type: L7                          
source:
  namespace: "default"
  pod_name: "frontend-abc123"
  labels: ["app=frontend","env=prod"]
  identity: 12345
destination:
  namespace: "default" 
  pod_name: "backend-xyz789"
  labels: ["app=backend","env=prod"]
  identity: 67890
l4:
  TCP:
    source_port: 54321
    destination_port: 8080
l7:
  http:
    method: GET
    url: "http://backend:8080/api/users"
    protocol: HTTP/1.1
    code: 200
verdict: FORWARDED
traffic_direction: INGRESS
node_name: "kind-worker"
```

For a dropped connection:

```
l7: null
l4:
  TCP:
    source_port: 54321
    destination_port: 9090
verdict: DROPPED
drop_reason: POLICY_DENIED (181)
```

**Drop reason codes** (selected):

| Code | Meaning |
|------|---------|
| 181 | `POLICY_DENIED` — no matching allow rule |
| 2 | `CT_MISSING_ENTRY` — no conntrack entry (usually a stale RST) |
| 132 | `UNSUPPORTED_L3_PROTOCOL` — non-IPv4/6 |
| 153 | `MISSED_TAIL_CALL` — BPF tail call chain broken (bug) |
| 164 | `INVALID_IP_SOURCE` — source IP not in ipcache |

---

## Hubble CLI Deep Dive

### Installation and Setup

```bash
HUBBLE_VERSION=v0.13.0
OS=$(uname -s | tr '[:upper:]' '[:lower:]')
ARCH=$(uname -m | sed 's/x86_64/amd64/' | sed 's/aarch64/arm64/')
curl -LO "https://github.com/cilium/hubble/releases/download/${HUBBLE_VERSION}/hubble-${OS}-${ARCH}.tar.gz"
tar xzf hubble-${OS}-${ARCH}.tar.gz
mv hubble /usr/local/bin/

# Port-forward to the relay (use this in development; in production use a LoadBalancer)
kubectl -n kube-system port-forward svc/hubble-relay 4245:443 &

# Check connectivity
hubble status --server localhost:4245
```

### Filtering Flows

```bash
# All flows in a namespace
hubble observe --namespace dojo-cilium --server localhost:4245

# Only dropped flows
hubble observe --verdict DROPPED

# Only HTTP flows with errors
hubble observe --protocol http --http-status-code 5..

# From a specific pod (by label)
hubble observe --from-label app=frontend --to-label app=backend

# Between two specific pods
hubble observe --from-pod default/frontend-abc123 --to-pod default/backend-xyz789

# Flows in the last 10 minutes
hubble observe --since 10m

# As JSON for jq processing
hubble observe --output json | jq '.flow.verdict'

# Count dropped flows per source
hubble observe --verdict DROPPED --output json | \
  jq -r '.flow.source.pod_name' | sort | uniq -c | sort -rn
```

### JSON Output Schema

The `--output json` mode emits one JSON object per line (NDJSON). Important fields:

```json
{
  "flow": {
    "time": "2026-11-30T10:00:00.001Z",
    "verdict": "DROPPED",
    "drop_reason_desc": "POLICY_DENIED",
    "source": {"namespace": "...", "pod_name": "...", "labels": [...]},
    "destination": {"namespace": "...", "pod_name": "...", "labels": [...]},
    "l4": {"TCP": {"source_port": 54321, "destination_port": 8080}},
    "l7": {"http": {"method": "GET", "url": "...", "code": 403}},
    "traffic_direction": "INGRESS",
    "node_name": "kind-worker"
  }
}
```

---

## Hubble Relay

Hubble Relay aggregates flows from all nodes' local Hubble gRPC servers (port 4244) into a single endpoint (port 4245). Without Relay, the CLI would have to connect to each node individually.

```
Node 1 cilium-agent:4244 ──────┐
Node 2 cilium-agent:4244 ──────┤──► hubble-relay:4245 ──► CLI / UI
Node 3 cilium-agent:4244 ──────┘
```

The Relay is a DaemonSet-adjacent Deployment, typically 1 replica. It reconnects automatically if agents restart. Flows have a maximum retention of `flowBufferSize` events per node (default 4096); older events are overwritten.

```bash
kubectl -n kube-system get deploy hubble-relay
kubectl -n kube-system logs deploy/hubble-relay
```

---

## Hubble UI

The web UI provides a service dependency map built from real traffic flows:

```bash
# Open in browser (port-forwards automatically)
cilium hubble ui

# Manual port-forward
kubectl -n kube-system port-forward svc/hubble-ui 12000:80 &
# Open http://localhost:12000
```

The UI shows:
- Service-to-service connections as directed edges
- Edge color: green (forwarded), red (dropped), blue (redirected)
- Filtering by namespace, pod, verdict, protocol
- Flow table with per-connection detail

---

## Hubble Metrics

Hubble exports Prometheus metrics via the `/metrics` endpoint on the cilium-agent pod (port 9962 by default).

**Enabling specific metrics** in Helm values:

```yaml
hubble:
  metrics:
    enabled: true
    port: 9965
    serviceMonitor:
      enabled: true    # if Prometheus Operator is installed
    enableOpenMetrics: true
    config: |
      - dns:query;ignoreAAAA
      - drop:sourceContext=pod-short;destinationContext=pod-short
      - flow:sourceContext=workload-name;destinationContext=workload-name;labelsContext=source_namespace,destination_namespace
      - http:exemplars=true;labelsContext=source_ip,source_namespace,source_workload,destination_ip,destination_namespace,destination_workload,traffic_direction
      - httpV2:exemplars=true;labelsContext=source_ip,source_namespace,source_workload,destination_ip,destination_namespace,destination_workload,traffic_direction
      - port-distribution:any
      - tcp:any
```

**Key metrics** (available after enabling `http` and `drop`):

| Metric | Type | Description |
|--------|------|-------------|
| `hubble_drop_total{reason,source,destination}` | Counter | Drops by reason and pod pair |
| `hubble_flows_processed_total{type,verdict,direction}` | Counter | All flows by verdict |
| `hubble_http_requests_total{status_code,method,source,destination}` | Counter | HTTP requests |
| `hubble_http_request_duration_seconds{method,source,destination}` | Histogram | HTTP latency |
| `hubble_dns_queries_total{rcode,ips_returned}` | Counter | DNS query outcomes |
| `hubble_tcp_flags_total{flag,source,destination}` | Counter | TCP flag distribution |

---

## Four Golden Signals from Hubble

**1. Traffic / Request Rate**

```promql
rate(hubble_http_requests_total{destination_namespace="dojo-cilium"}[5m])
```

Or from raw flows counter:

```promql
rate(hubble_flows_processed_total{verdict="FORWARDED", type="L7"}[5m])
```

**2. Error Rate**

```promql
# HTTP 5xx error rate as a fraction
sum(rate(hubble_http_requests_total{status_code=~"5.."}[5m]))
  /
sum(rate(hubble_http_requests_total[5m]))
```

```promql
# Policy-denied drop rate
rate(hubble_drop_total{reason="POLICY_DENIED"}[5m])
```

**3. Latency (p50, p99)**

```promql
histogram_quantile(
  0.99,
  sum(rate(hubble_http_request_duration_seconds_bucket{destination_workload="backend"}[5m])) by (le)
)
```

**4. Saturation** — Hubble does not directly measure queue depth, but ring buffer overflow is observable:

```promql
# Ring buffer overflow events (flows dropped due to full ring buffer)
rate(hubble_flows_processed_total{type="Lost"}[5m])
```

A non-zero `Lost` rate means the Hubble server cannot drain its ring buffer fast enough — increase `hubble.eventBufferCapacity` or reduce sampling rate.

---

## Flow Filtering for Incident Response

During an incident (unexpected traffic drop, policy regression), use Hubble to quickly identify the offending policy:

```bash
# Find all POLICY_DENIED drops in the last hour
hubble observe \
  --since 1h \
  --verdict DROPPED \
  --output json \
  | python3 -c "
import sys, json
for line in sys.stdin:
  f = json.loads(line).get('flow', {})
  if f.get('drop_reason_desc') == 'POLICY_DENIED':
    src = f.get('source', {}).get('pod_name', 'unknown')
    dst = f.get('destination', {}).get('pod_name', 'unknown')
    port = f.get('l4', {}).get('TCP', {}).get('destination_port', '?')
    print(f'{src} -> {dst}:{port}')
"
```

For a network policy regression after a deployment:

```bash
# Compare drop rates before and after deploy
hubble observe --since 10m --verdict DROPPED --namespace production --output json | \
  jq -r '[.flow.source.labels[], .flow.destination.pod_name, .flow.l4.TCP.destination_port] | @csv'
```

---

## Key Takeaways

- Hubble flow events are emitted by BPF programs at zero cost — there's no port mirroring overhead.
- Every flow has Kubernetes metadata (pod, namespace, labels, identity) attached by the Hubble server, not in BPF.
- Hubble Relay aggregates flows from all nodes; the CLI/UI connect to Relay, not individual agents.
- The four golden signals (rate, errors, latency, saturation) are all available from Hubble metrics with Prometheus scraping.
- For incident response, `hubble observe --verdict DROPPED --output json` gives the fastest path to identifying which policy is blocking traffic.

## Debugging Hubble Observability

| Symptom | Likely cause | Fix |
|---------|-------------|-----|
| `hubble status` returns "context deadline exceeded" | Hubble Relay is not running or port-forward is broken | Check `kubectl -n kube-system get deploy hubble-relay`; restart the port-forward |
| `hubble observe` returns no flows for a namespace | Hubble is enabled on cilium-agent but `flowBufferSize` is too small and buffer has rolled over | Increase `hubble.eventBufferCapacity` in Helm values and redeploy |
| `hubble_drop_total` metric is missing from Prometheus | `drop` metric not listed in `hubble.metrics.config` | Add `- drop:sourceContext=pod-short;destinationContext=pod-short` to the metrics config |
| `hubble_http_request_duration_seconds` histogram is missing | `http` metric not enabled or Envoy L7 proxy not in the traffic path | Enable `http` in `hubble.metrics.config`; ensure the connection triggers L7 inspection |
| Flows show source as `world` instead of a pod name | Source pod is external (node-local or external IP); not in Cilium's ipcache | Expected behavior for external traffic; `world` is the reserved identity for non-cluster IPs |
| `hubble observe --since 1h` returns fewer flows than expected | Ring buffer retention is limited to `flowBufferSize` events per node (default 4096) | Increase `hubble.eventBufferCapacity` or export flows to a persistent store (Kafka, S3) |
| Hubble UI shows empty service map for a namespace | No flows in the last time window; services have no traffic | Generate traffic with `kubectl exec ... -- curl`; check that `hubble-relay` is healthy |

### Diagnose each

```bash
# Check Hubble Relay is running and connected to all agents
kubectl -n kube-system logs deploy/hubble-relay | grep -E "connected|error|disconnected"

# Check ring buffer overflow rate (non-zero means flows are being lost)
kubectl -n kube-system exec ds/cilium -- \
  cilium monitor --type=drop 2>&1 | grep "lost events"

# Count POLICY_DENIED drops per source pod in the last 10 minutes
hubble observe --since 10m --verdict DROPPED --output json \
  | jq -r '.flow.source.pod_name // "unknown"' | sort | uniq -c | sort -rn

# Confirm which metrics are enabled on a cilium-agent pod
kubectl -n kube-system exec ds/cilium -- \
  curl -s localhost:9962/metrics | grep hubble_ | grep -v '^#' | cut -d'{' -f1 | sort -u
```

## Checkpoint

You're ready for the next module when you can, without looking anything up:

1. Explain why Hubble flow observation has near-zero overhead compared to tcpdump-based packet capture.
2. Describe the full Hubble architecture: from BPF ring buffer through hubble-relay to the CLI, and explain what Hubble Relay adds.
3. Explain what `drop_reason: POLICY_DENIED (181)` in a flow event means and write the `hubble observe` command to find all such flows in the last hour.
4. Write the PromQL query for the HTTP 5xx error rate as a fraction of total requests for a specific destination namespace.
5. Explain what a non-zero `hubble_flows_processed_total{type="Lost"}` rate means and what you change to fix it.
6. Describe the four Hubble flow fields that identify source and destination at the Kubernetes level (not IP level).
7. Explain the difference between a `FORWARDED` verdict and a `REDIRECTED` verdict in Hubble flow output.
8. Write the shell pipeline using `hubble observe --output json` and `jq` to find the top 5 source pods generating `POLICY_DENIED` drops.

➡ Next: Module 5 — BGP & Load Balancing
