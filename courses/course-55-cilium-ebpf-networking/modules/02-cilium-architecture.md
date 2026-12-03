# Cilium Architecture: Agent, Operator, BPF Datapath, and Hubble

> **Module 02 · Course 55** — Cilium is not a monolith. It's a carefully layered stack: a per-node agent, a cluster-scoped operator, a CNI plugin, a BPF datapath, and an observability layer called Hubble. Understanding where each component runs and what it owns is prerequisite knowledge for every challenge in this course.

---

## Component Overview

```
Control Plane                      Data Plane
─────────────                      ──────────
Kubernetes API ──────────────────► cilium-agent (DaemonSet, per node)
     │                                   │
     │  watch CiliumNetworkPolicy         │ write BPF maps
     │  watch Endpoints                  │ manage veth pairs
     │  watch Services                   │ attach TC/XDP programs
     │                                   │
cilium-operator (Deployment, 1–2)         │
     │                                   │
     │  GC deleted endpoints             ▼
     │  sync NodeCIDR                BPF datapath (kernel)
     │  manage CiliumIdentity CR         │
     │                              ──────────────
     ▼                              XDP programs  (NIC hook)
CRD storage in etcd                TC  programs  (veth hook)
  CiliumIdentity                   Socket programs (connect/bind)
  CiliumEndpoint
  CiliumNetworkPolicy              Hubble (observability)
  CiliumBGPPeeringPolicy               │
                                   hubble-relay (DaemonSet)
                                       │
                                   hubble-ui (Deployment)
```

---

## cilium-agent

The agent runs as a privileged DaemonSet pod on every node. It is the bridge between the Kubernetes control plane and the BPF datapath.

**What it owns:**
- Watches the Kubernetes API for Pod, Service, Endpoint, and Namespace events
- Watches CiliumNetworkPolicy, CiliumClusterwideNetworkPolicy, CiliumBGPPeeringPolicy, and other Cilium CRDs
- Allocates a numeric security identity for every unique set of labels (endpoint identity)
- Compiles policy rules into BPF map entries
- Creates and manages veth pairs for pods
- Loads, attaches, and pins BPF programs on node interfaces
- Runs the Hubble gRPC server locally on port 4244

**Health check:**

```bash
kubectl -n kube-system exec ds/cilium -- cilium status --brief
kubectl -n kube-system exec ds/cilium -- cilium endpoint list
```

**Key configuration flags (Helm values):**

```yaml
kubeProxyReplacement: true          # replace kube-proxy with BPF
bpf.masquerade: true                # BPF-based masquerade (not iptables MASQUERADE)
enableIPv6: false
tunnel: disabled                    # native routing (no VXLAN/Geneve)
autoDirectNodeRoutes: true          # inject routes to other node CIDRs
loadBalancer.mode: dsr              # Direct Server Return for Services
```

---

## CNI Plugin

When a pod is scheduled, kubelet calls the CNI plugin binary at `/opt/cni/bin/cilium-cni`. The plugin:

1. Creates a veth pair: `lxcXXXX` on the host, `eth0` inside the pod netns
2. Assigns an IP from the node's PodCIDR
3. Configures routing inside the pod netns (default route via host)
4. Notifies cilium-agent via a local Unix socket that a new endpoint exists

cilium-agent then allocates a security identity for the pod's labels, generates the BPF policy map, and attaches TC programs to `lxcXXXX`.

```bash
# See all managed endpoints on a node
kubectl -n kube-system exec ds/cilium -- cilium endpoint list

# Inspect a specific endpoint's BPF configuration
kubectl -n kube-system exec ds/cilium -- cilium endpoint get <id>
```

---

## BPF Datapath vs iptables

The traditional Kubernetes networking path with kube-proxy:

```
Outgoing packet (pod → ClusterIP)
   pod eth0
      │  netfilter OUTPUT
      │  DNAT rule: ClusterIP:port → backend:port
      │  POSTROUTING MASQUERADE
      ▼
  node eth0 → network
```

iptables scales O(N) with the number of rules. 10,000 Services = 10,000 iptables rules per node, evaluated sequentially.

Cilium's BPF datapath:

```
Outgoing packet (pod → ClusterIP)
   pod eth0
      │  socket-level hook (at connect() syscall)
      │  BPF program rewrites dest to backend IP directly
      │  NO iptables traversal
      ▼
  direct to backend via kernel routing
```

The service lookup is an O(1) hash map lookup. 100,000 Services = same latency as 10 Services.

For `kubeProxyReplacement=true`:
- kube-proxy is not installed or is bypassed entirely
- All ClusterIP, NodePort, ExternalIP, and LoadBalancer services are handled by BPF
- Conntrack is done in BPF (not kernel conntrack)
- MASQUERADE is done in BPF (not iptables POSTROUTING)

Verify kube-proxy replacement status:

```bash
kubectl -n kube-system exec ds/cilium -- cilium status | grep -i kube-proxy
# Should show: KubeProxy: disabled
```

---

## Security Identity Model

Every Cilium endpoint (pod) has a numeric identity derived from its labels. This is the fundamental abstraction that makes Cilium's network policy model label-based rather than IP-based.

```
Labels: {app=frontend, env=prod, k8s:namespace=default}
   │
   ▼
SHA-256 hash of sorted label set
   │
   ▼
Numeric identity: 12345 (assigned by cilium-operator)
```

Stored in:
- `CiliumIdentity` CR in Kubernetes
- `cilium_ipcache` BPF map: IP → identity

When pod A sends a packet to pod B:
1. TC egress program on A's veth reads B's IP
2. Looks up B's IP in `cilium_ipcache` → gets identity 12345
3. Looks up (A's identity, 12345, port, proto) in A's policy map
4. If allowed: `TC_ACT_OK`. If denied: `TC_ACT_SHOT`

This means IP address changes (pod restarts) are invisible to policy — policy is label-keyed, not IP-keyed.

---

## cilium-operator

The operator runs as a Deployment (typically 2 replicas for HA) in `kube-system`. It handles cluster-scoped operations that should not run per-node:

- **Identity GC**: Deletes `CiliumIdentity` CRs for identities no longer referenced by any endpoint
- **Endpoint GC**: Cleans up stale `CiliumEndpoint` CRs after pod deletion
- **IPAM**: In cluster-scoped IPAM modes (AWS ENI, Azure VNET), the operator manages IP allocation
- **NodeCIDR management**: Annotates nodes with PodCIDR for native routing mode
- **CRD initialization**: Creates Cilium CRDs on startup if they don't exist

The operator does not touch BPF maps. Its scope is Kubernetes API objects only.

```bash
kubectl -n kube-system get deploy cilium-operator
kubectl -n kube-system logs deploy/cilium-operator | grep -i error
```

---

## Hubble: Observability Layer

Hubble is Cilium's observability system. It reads the flow events that BPF programs emit and makes them available via gRPC, Prometheus metrics, and a web UI.

### Architecture

```
BPF datapath
   │
   │ perf ring buffer (per CPU)
   ▼
Hubble server (inside cilium-agent)
   │ gRPC on unix:///var/run/cilium/hubble.sock
   ▼
hubble-relay (DaemonSet)
   │ aggregates flows from all nodes
   │ gRPC on :4245
   ▼
hubble-ui (Deployment)         hubble CLI
   │                              │
   ▼                              ▼
 Web UI (port 12000)           terminal flow viewer
```

### Hubble CLI

```bash
# Install (on a node with Cilium running)
HUBBLE_VERSION=v0.13.0
curl -LO https://github.com/cilium/hubble/releases/download/$HUBBLE_VERSION/hubble-linux-amd64.tar.gz

# Port-forward the relay
kubectl -n kube-system port-forward svc/hubble-relay 4245:443 &

# Observe all flows
hubble observe --server localhost:4245

# Filter by namespace
hubble observe --namespace dojo-cilium

# Filter dropped flows
hubble observe --verdict DROPPED

# Filter by pod label
hubble observe --label app=frontend

# Golden signals
hubble observe --protocol http --verdict DROPPED    # error rate
hubble observe --protocol http | grep -c "200 OK"   # request rate
```

### Flow Events

Each Hubble flow event contains:
- `time`: RFC3339 timestamp
- `source`: `{namespace, pod_name, labels, identity}`
- `destination`: same structure
- `l4`: protocol-specific fields (TCP flags, UDP, ICMPv4)
- `l7`: HTTP method/status, DNS query/response, Kafka topic
- `verdict`: `FORWARDED`, `DROPPED`, `REDIRECTED`, `AUDIT`
- `drop_reason`: if DROPPED: `POLICY_DENIED`, `CT_MISSING_ENTRY`, etc.
- `traffic_direction`: `INGRESS` or `EGRESS`
- `is_reply`: boolean — distinguishes request from response

---

## Cilium CLI

The `cilium` CLI (not to be confused with the `cilium` kubectl plugin) is the operator's control tool:

```bash
# Install
CILIUM_CLI_VERSION=v0.16.19
curl -LO https://github.com/cilium/cilium-cli/releases/download/$CILIUM_CLI_VERSION/cilium-linux-amd64.tar.gz

# Install Cilium on a cluster
cilium install --version v1.15.5

# Check status
cilium status --wait

# Run the connectivity test suite
cilium connectivity test

# Enable Hubble
cilium hubble enable

# Open Hubble UI
cilium hubble ui
```

Inside the DaemonSet pod, the `cilium` binary provides deep inspection:

```bash
kubectl -n kube-system exec -it ds/cilium -- cilium monitor   # live BPF events
kubectl -n kube-system exec -it ds/cilium -- cilium bpf map list
kubectl -n kube-system exec -it ds/cilium -- cilium policy get
kubectl -n kube-system exec -it ds/cilium -- cilium service list
kubectl -n kube-system exec -it ds/cilium -- cilium identity list
```

---

## Network Policy Enforcement Modes

Cilium has three enforcement modes, configured per-endpoint:

**default** — Policy is enforced only when at least one `CiliumNetworkPolicy` selects the endpoint. Without any matching policy, all traffic is allowed. This is the safest migration path from a cluster with no network policy.

**always** — Every endpoint is put in "enforcement mode" regardless of whether any policy selects it. With no matching policy, all traffic is *denied*. Requires you to write an explicit allow-all policy for endpoints that don't yet have fine-grained policy.

**never** — Policy is never enforced. Used for debugging.

```yaml
# Helm value
policyEnforcementMode: "default"  # or "always" or "never"
```

---

## Key Takeaways

- cilium-agent is the per-node brain: it translates K8s objects into BPF map entries and manages interface lifecycle.
- The CNI plugin creates veth pairs and notifies the agent; the agent attaches BPF programs.
- The identity model is label-based, not IP-based. Pod restarts don't invalidate policy.
- `kubeProxyReplacement=true` removes iptables and conntrack entirely from the forwarding path.
- Hubble observability is built into the datapath — it reads from BPF ring buffers, not from tapped packets.

## Debugging Cilium Architecture

| Symptom | Likely cause | Fix |
|---------|-------------|-----|
| `cilium status` shows `KubeProxy: enabled` when you expect it disabled | `kubeProxyReplacement` is not set to `true` or kube-proxy DaemonSet is still running | Set `kubeProxyReplacement=true` in Helm values and remove the kube-proxy DaemonSet |
| Pod cannot reach a Service; `cilium service list` shows the Service with 0 backends | The Service's Endpoints object has no ready addresses (all pods failing readiness probes) | Fix the backend pods' readiness probes; check `kubectl get endpoints <svc>` |
| cilium-agent Pod is in `CrashLoopBackOff` on node startup | Kernel version too old (< 4.19) or required kernel config missing (`CONFIG_BPF_SYSCALL`) | Check kernel version with `uname -r`; ensure `CONFIG_BPF_SYSCALL=y` in kernel config |
| New pod has no network connectivity; endpoint not in `cilium endpoint list` | CNI plugin failed to call cilium-agent via the Unix socket during pod creation | Check cilium-agent logs for `endpoint add` errors; ensure `/var/run/cilium/cilium.sock` exists on the node |
| cilium-operator logs show identity GC is deleting in-use identities | GC interval is too aggressive; identities being recycled before endpoints restart | Increase `--identity-gc-interval` on the cilium-operator |
| `cilium bpf map list` shows maps with 0 entries after node reboot | BPF filesystem not mounted persistently at `/sys/fs/bpf`; pinned maps lost | Mount `bpffs` at `/sys/fs/bpf` via systemd unit or cloud-init before kubelet starts |
| All traffic from a pod is allowed even with `policyEnforcementMode: always` | The endpoint is in `disabled` enforcement state; policy compilation failed silently | Run `cilium endpoint get <id>` and check the `policy.policyEnabled` field |

### Diagnose each

```bash
# Overall health of Cilium on the current node
kubectl -n kube-system exec ds/cilium -- cilium status --brief

# List all endpoints and their enforcement state
kubectl -n kube-system exec ds/cilium -- cilium endpoint list

# Inspect a specific endpoint's BPF state and policy
kubectl -n kube-system exec ds/cilium -- cilium endpoint get <endpoint-id>

# Check kube-proxy replacement status
kubectl -n kube-system exec ds/cilium -- cilium status | grep -i proxy

# Check the ipcache for a specific pod IP
kubectl -n kube-system exec ds/cilium -- cilium bpf ipcache get <pod-ip>
```

## Checkpoint

You're ready for the next module when you can, without looking anything up:

1. Describe the sequence of events from pod scheduling to the pod having a working IP and BPF programs attached.
2. Explain what a Cilium security identity is, how it is derived from pod labels, and where it is stored (two places).
3. Explain what `kubeProxyReplacement=true` changes in the data plane and name four Service types that Cilium then handles entirely in BPF.
4. Explain the O(1) vs O(N) difference between BPF Service lookup and iptables DNAT rules, and why this matters at 10,000 Services.
5. Describe what the cilium-operator does and explain why it runs as a Deployment (not a DaemonSet) with 2 replicas.
6. Explain the three `policyEnforcementMode` values and describe the traffic behavior of an endpoint with no matching policy in each mode.
7. Explain the Hubble observability architecture: from BPF ring buffer through hubble-relay to the CLI.
8. Describe what BPF map pinning at `/sys/fs/bpf/tc/globals/` enables for policy updates and explain why cilium-agent can update policy without reloading BPF programs.

➡ Next: Module 3 — Network Policies
