# Multicluster Mesh: Cilium Cluster Mesh, Global Services, and Cross-Cluster Routing

> **Module 06 · Course 55** — Cilium Cluster Mesh extends Cilium's identity model and service discovery across multiple independent Kubernetes clusters. This enables pod-to-pod connectivity without VPNs, global services that span cluster boundaries, and unified network policy across clusters.

---

## The Multicluster Problem

Running multiple Kubernetes clusters is common: separate clusters for staging and production, regional clusters, or regulatory isolation. The standard problems:

1. **Pod-to-pod connectivity** — pods in cluster A can't reach pods in cluster B without a VPN or transit gateway
2. **Service discovery** — DNS doesn't cross cluster boundaries; services in cluster B aren't visible to cluster A
3. **Failover** — if cluster A's service fails, there's no mechanism to route to cluster B's equivalent

Traditional solutions: VPN mesh (WireGuard, IPSec), external load balancers, or service mesh control planes (Istio with multicluster mode). Each has significant operational overhead.

Cilium Cluster Mesh solves all three by extending the identity and routing model to span clusters.

---

## Architecture

```
Cluster A                                    Cluster B
─────────────────────────────                ─────────────────────────────
kube-apiserver                               kube-apiserver
    │                                            │
cilium-agent (per node)                      cilium-agent (per node)
    │                                            │
    │  watch remote etcd                         │  watch remote etcd
    ▼                                            ▼
clustermesh-apiserver  ◄────────────────►  clustermesh-apiserver
  (kube-apiserver proxy)                    (kube-apiserver proxy)
    │
    │  sync CiliumEndpoints, identities, services
    ▼
cilium-agent on cluster-A nodes
  populates cilium_ipcache with remote pod IPs
  populates BPF service map with remote backends
```

The `clustermesh-apiserver` is a lightweight proxy that exposes a filtered view of the Kubernetes API (only Cilium-relevant objects: CiliumEndpoints, CiliumIdentities, Services). Remote agents connect to it over mTLS and watch for endpoint and identity changes.

---

## Cluster Mesh Setup

**Prerequisites:**
- Each cluster must have a unique `cluster-name` and `cluster-id` (1–255)
- Pod CIDRs must not overlap across clusters
- Cilium must be installed with Cluster Mesh support enabled

**Setup steps:**

```bash
# On cluster A
cilium clustermesh enable --service-type LoadBalancer
cilium clustermesh status

# On cluster B
cilium clustermesh enable --service-type LoadBalancer

# Connect the clusters (bidirectional)
cilium clustermesh connect \
  --destination-context kind-cluster-b \
  --source-context kind-cluster-a

# Verify peering
cilium clustermesh status --wait
```

The `connect` command:
1. Extracts the clustermesh-apiserver TLS CA certificate from cluster A
2. Creates a Kubernetes Secret in cluster B with the CA + client cert
3. Creates a `CiliumClusterConfig` CR in cluster B pointing to cluster A's endpoint

After peering:

```bash
# Cluster A's cilium-agent now watches cluster B's endpoints
kubectl -n kube-system exec ds/cilium -- cilium bpf ipcache list | grep "cluster-b"
```

---

## Remote Endpoints and Identity

When cluster B has a pod `backend-xyz` with identity 67890, cluster A's agents learn about it via the remote watch. The identity number is prefixed with the cluster ID to avoid collisions:

```
Cluster B identity 67890 → becomes 2<<16|67890 in cluster A's ipcache
                           (cluster-id=2)
```

Cluster A's BPF ipcache now has an entry:
```
IP: 10.1.2.3 (cluster-B pod) → identity: 198962 (cluster-B:67890)
```

Policy in cluster A that references cluster B identities:

```yaml
egress:
- toEndpoints:
  - matchLabels:
      app: backend
      io.cilium.k8s.policy.cluster: cluster-b   # cluster-scoped label
```

This label `io.cilium.k8s.policy.cluster` is automatically added by Cilium to every remote endpoint's identity.

---

## Global Services

A global service is a Kubernetes Service annotated to be served from backends across all clusters:

```yaml
# In cluster A
apiVersion: v1
kind: Service
metadata:
  name: payments-api
  namespace: payments
  annotations:
    service.cilium.io/global: "true"           # make this a global service
    service.cilium.io/shared: "true"           # advertise backends to remote clusters
spec:
  selector:
    app: payments-api
  ports:
  - port: 8080
```

```yaml
# In cluster B (identical name/namespace)
apiVersion: v1
kind: Service
metadata:
  name: payments-api
  namespace: payments
  annotations:
    service.cilium.io/global: "true"
    service.cilium.io/shared: "true"
spec:
  selector:
    app: payments-api
  ports:
  - port: 8080
```

With both services annotated `global: "true"`:
- Cluster A's LB table includes backends from both cluster A *and* cluster B
- Requests to `payments-api.payments.svc.cluster.local` from cluster A are balanced across all healthy backends in both clusters
- Hubble flows show cross-cluster traffic with the remote cluster label

```bash
kubectl -n kube-system exec ds/cilium -- cilium service list | grep payments-api
# 10.96.100.1:8080 (Cluster=cluster-a backends=4) + (Cluster=cluster-b backends=3)
```

**Affinity control** — prefer local cluster backends, fall back to remote only if none are healthy:

```yaml
annotations:
  service.cilium.io/global: "true"
  service.cilium.io/affinity: "local"    # or "remote" or "none"
```

---

## Pod-to-Pod Cross-Cluster Routing

For direct pod-to-pod connectivity (without going through the Service), the clusters need network-level reachability. Options:

**Tunnel mode (Geneve/VXLAN)** — Each node establishes a tunnel to nodes in the remote cluster. Works when clusters are in the same VPC or have routable node IPs. Configure via `clustermesh.tunnelMode: geneve`.

**Native routing** — Pod CIDRs are routed between clusters via your network fabric (BGP with the upstream router, VPC peering, or static routes). Requires non-overlapping pod CIDRs and routable node networks.

**WireGuard with Cluster Mesh** — Enable Cilium's built-in WireGuard transparent encryption (`encryption.type: wireguard`) in both clusters. Cluster Mesh traffic is automatically encrypted.

---

## Federated Network Policy

Policies in cluster A reference cluster B identities via the `io.cilium.k8s.policy.cluster` label:

```yaml
# In cluster A: allow ingress from cluster B frontend
apiVersion: cilium.io/v2
kind: CiliumNetworkPolicy
metadata:
  name: allow-cross-cluster-frontend
  namespace: api
spec:
  endpointSelector:
    matchLabels:
      app: api-server
  ingress:
  - fromEndpoints:
    - matchLabels:
        app: frontend
        io.cilium.k8s.policy.cluster: cluster-b
    toPorts:
    - ports:
      - port: "8080"
        protocol: TCP
```

This policy is enforced by BPF on cluster A's nodes. No controller in cluster B is involved.

---

## Troubleshooting Cluster Mesh

```bash
# Check mesh connectivity
cilium clustermesh status

# Inspect remote service backends
kubectl -n kube-system exec ds/cilium -- cilium service list

# Check if remote endpoints are in ipcache
kubectl -n kube-system exec ds/cilium -- cilium bpf ipcache list | grep WORLD-IPV4

# Check remote endpoint sync lag
kubectl -n kube-system logs ds/cilium | grep "remote cluster"

# Check clustermesh-apiserver health
kubectl -n kube-system get pods -l app=clustermesh-apiserver
kubectl -n kube-system logs deploy/clustermesh-apiserver
```

---

## Key Takeaways

- Cluster Mesh extends the Cilium identity model across clusters via a secure API proxy (clustermesh-apiserver).
- Remote pod IPs are added to the local cilium_ipcache with identity prefixed by cluster-id — policy enforcement works identically for local and remote pods.
- Global services annotated with `service.cilium.io/global=true` aggregate backends from all clusters into a single LB table.
- Cross-cluster policy uses `io.cilium.k8s.policy.cluster` label to scope rules to specific remote clusters.
- Affinity control (`service.cilium.io/affinity=local`) enables active-passive failover with local preference.

## Debugging Cluster Mesh

| Symptom | Likely cause | Fix |
|---------|-------------|-----|
| `cilium clustermesh status` shows a cluster as `unreachable` | clustermesh-apiserver TLS certificate expired or the remote cluster's Service IP changed | Re-run `cilium clustermesh connect` to refresh certificates and update the Service endpoint |
| Remote pod IPs are absent from local `cilium bpf ipcache list` | The remote cilium-agent is not syncing endpoints; watch connection to clustermesh-apiserver is broken | Check `kubectl -n kube-system logs ds/cilium | grep "remote cluster"`; restart cilium-agent on affected nodes |
| Global service sends traffic to remote cluster even when local backends are healthy | `service.cilium.io/affinity` is not set or is set to `none` | Add annotation `service.cilium.io/affinity: local` to prefer local backends |
| Cross-cluster policy denies traffic despite correct `fromEndpoints` selector | Missing `io.cilium.k8s.policy.cluster` label in the selector; remote cluster identity not properly scoped | Add `io.cilium.k8s.policy.cluster: <cluster-name>` to the `fromEndpoints` matchLabels |
| Cluster IDs conflict; identities overlap between clusters | Two clusters were assigned the same `cluster-id` (1–255) | Each cluster must have a unique `cluster-id` in Cilium Helm values; re-install with correct IDs |
| Pod CIDRs overlap between clusters; routing is broken | Cluster Mesh native routing requires non-overlapping pod CIDRs | Plan CIDRs before cluster deployment; use separate `/16` blocks per cluster |
| Service backends from remote cluster not visible in `cilium service list` | Service is not annotated `service.cilium.io/global: "true"` or `shared: "true"` on both sides | Add both annotations to the Service in each cluster |

### Diagnose each

```bash
# Check mesh health and which clusters are peered
cilium clustermesh status

# Check if remote endpoints are in the local ipcache
kubectl -n kube-system exec ds/cilium -- \
  cilium bpf ipcache list | grep "cluster-b"

# Inspect global service backend list (shows both local and remote backends)
kubectl -n kube-system exec ds/cilium -- \
  cilium service list | grep <service-name>

# Check clustermesh-apiserver logs for connection errors
kubectl -n kube-system logs deploy/clustermesh-apiserver | grep -E "error|Error|disconnect"

# Check remote endpoint sync lag in cilium-agent
kubectl -n kube-system logs ds/cilium | grep "remote cluster" | tail -20
```

## Checkpoint

You're ready for the next module when you can, without looking anything up:

1. Explain what the `clustermesh-apiserver` is, what it exposes, and why it's a filtered proxy rather than a direct kube-apiserver connection.
2. Describe how Cilium prevents identity collisions when cluster B's identity 67890 is imported into cluster A (what transformation is applied).
3. Walk through the `cilium clustermesh connect` command: what it extracts from the source cluster and what it creates in the destination cluster.
4. Explain what `service.cilium.io/global: "true"` and `service.cilium.io/shared: "true"` do separately on a Service and what happens if only one is set.
5. Explain what `service.cilium.io/affinity: local` does for failover and describe the sequence of events when all local backends fail.
6. Write the `CiliumNetworkPolicy` ingress rule that allows traffic only from pods with `app=frontend` running in cluster-b.
7. Describe the two routing options for pod-to-pod cross-cluster traffic (tunnel vs native routing) and state the prerequisite for each.
8. Explain why overlapping pod CIDRs between clusters break Cluster Mesh and how you detect the problem before it causes routing failures.

➡ Next: Module 7 — Tetragon Runtime Security
