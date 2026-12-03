# Cilium, eBPF Networking & Hubble — Learning Path & Syllabus

> **Difficulty:** Advanced  
> **Estimated time:** 20–28 h  
> **Prerequisites:** Course 07 (Networking & Service Mesh), Course 04 (CKA/CKAD/CKS), Linux kernel basics (syscalls, cgroups, namespaces), Comfort reading C pseudo-code and BPF bytecode  
> **Topics:** cilium, ebpf, networking, hubble, kubernetes, xdp, tetragon, bgp, cluster-mesh, bpf-maps

---

## About This Course

Go past iptables. Cilium replaces the entire Kubernetes networking and security stack with eBPF programs that run in the kernel — zero userspace hops for routing, L7-aware network policies, cryptographic identity, and production-grade observability via Hubble. This course starts at the BPF verifier and JIT compiler, builds up through Cilium's BPF datapath, CiliumNetworkPolicy (L3/L4/L7, FQDN, identity), BGP control plane, Cluster Mesh cross-cluster routing, Tetragon runtime security with LSM hooks, and Cilium's sidecar-free service mesh. Eight hands-on challenges on a kind cluster make you write real CiliumNetworkPolicies, instrument Hubble metrics, author TracingPolicies, and read XDP program annotations — the skills an SRE needs to operate Cilium in production.

---

## Modules

This course has **8 guided reading modules**. Work through them in order — each ends with a Checkpoint section to test your understanding before moving on.

### Module 01: eBPF Networking Primer: BPF Maps, XDP, TC Hooks, and the Verifier

> **Module 01 · Course 55** — Everything Cilium does is an eBPF program. Before you can reason about Cilium's datapath, you need to understand the substrate: what BPF maps are, where programs attach in the network stack, how the verifier decides if a program is safe, and how JIT turns BPF bytecode into native machine code at load time.

### Module 02: Cilium Architecture: Agent, Operator, BPF Datapath, and Hubble

> **Module 02 · Course 55** — Cilium is not a monolith. It's a carefully layered stack: a per-node agent, a cluster-scoped operator, a CNI plugin, a BPF datapath, and an observability layer called Hubble. Understanding where each component runs and what it owns is prerequisite knowledge for every challenge in this course.

### Module 03: Network Policies: L3/L4/L7, FQDN, Identity, and toServices

> **Module 03 · Course 55** — Cilium's network policy model extends Kubernetes NetworkPolicy with L7 HTTP/gRPC rules, FQDN-based egress control, label-identity selectors, and service-aware toServices. This module covers the full policy grammar and the BPF mechanisms that enforce it.

### Module 04: Hubble Observability: Flows, Metrics, Golden Signals, and Relay

> **Module 04 · Course 55** — Hubble is Cilium's observability system. Because Cilium processes every packet in BPF, it can emit structured flow events at line rate without packet capture overhead. This module covers the flow model, Hubble Relay architecture, metrics export, and how to extract the four golden signals from a live cluster.

### Module 05: BGP & Load Balancing: BGP Control Plane, LB-IPAM, and L2 Announcements

> **Module 05 · Course 55** — On bare-metal and on-premises clusters, there is no cloud load balancer to provision. Cilium solves this with an integrated BGP control plane (speaks BGP with your upstream routers), LB-IPAM (allocates VIPs from your on-prem IP pools), and L2 announcements (ARP/NDP for simple flat-network setups). This module covers the full stack from IP allocation to route advertisement.

### Module 06: Multicluster Mesh: Cilium Cluster Mesh, Global Services, and Cross-Cluster Routing

> **Module 06 · Course 55** — Cilium Cluster Mesh extends Cilium's identity model and service discovery across multiple independent Kubernetes clusters. This enables pod-to-pod connectivity without VPNs, global services that span cluster boundaries, and unified network policy across clusters.

### Module 07: Tetragon Runtime Security: Tracing Policies, LSM Hooks, and Process Monitoring

> **Module 07 · Course 55** — Tetragon is Cilium's eBPF-based runtime security component. Unlike Falco (which hooks syscalls via ptrace or eBPF seccomp), Tetragon attaches at kernel function boundaries — LSM hooks, kprobes, and tracepoints — giving it sub-millisecond enforcement with no kernel module required. This module covers TracingPolicy authoring, process execution monitoring, file access control, and LSM enforcement.

### Module 08: Cilium Service Mesh: Sidecar-Free mTLS, Envoy Integration, and Gateway API

> **Module 08 · Course 55** — Traditional service meshes (Istio, Linkerd) inject sidecar proxy containers into every pod. Cilium's service mesh is sidecar-free: mTLS, L7 load balancing, and traffic management are handled by per-node Envoy instances managed by Cilium, combined with eBPF socket-level interception. This module covers the architecture, mTLS configuration, Envoy integration, and Kubernetes Gateway API support.

---

## Challenges

This course has **8 hands-on challenges**. Each challenge plants a scenario in your terminal; you investigate and capture the flag.

| # | Challenge | Difficulty | Type | Est. | Points |
|---|-----------|-----------|------|------|--------|
| 1 | L7 HTTP Policy Enforcement | Hard | verifier | 45 min | 200 pts |
| 2 | Hubble Flow Analysis | Hard | verifier | 40 min | 200 pts |
| 3 | FQDN-Based Egress Policy | Hard | verifier | 35 min | 200 pts |
| 4 | Identity-Based Service Isolation | Insane | verifier | 60 min | 350 pts |
| 5 | Hubble Metrics for Golden Signals | Hard | verifier | 35 min | 200 pts |
| 6 | Tetragon Exec Monitor | Insane | verifier | 55 min | 350 pts |
| 7 | Cluster Mesh Global Service | Hard | verifier | 40 min | 200 pts |
| 8 | XDP Drop Program Discovery | Medium | discovery | 25 min | 100 pts |

### Challenge Objectives

**1. L7 HTTP Policy Enforcement:** Create a CiliumNetworkPolicy that allows GET requests to /api but denies POST requests on port 8080. Prove Cilium's L7 enforcement is working.
**2. Hubble Flow Analysis:** Use Hubble to identify a dropped flow between two pods, then write the source and destination to a ConfigMap so the verifier can confirm your analysis.
**3. FQDN-Based Egress Policy:** Create a CiliumNetworkPolicy that uses toFQDNs to allow egress from a pod to example.com by DNS name instead of IP address.
**4. Identity-Based Service Isolation:** Write three CiliumNetworkPolicies that isolate three services using Cilium identity labels. Each service must only accept traffic from its designated caller, enforced via toEndpoints selectors.
**5. Hubble Metrics for Golden Signals:** Configure Cilium's Hubble metrics to export HTTP request rate, error rate, and latency for the dojo-cilium namespace by editing the Cilium ConfigMap.
**6. Tetragon Exec Monitor:** Write a TracingPolicy that fires on execve of /bin/bash in dojo-cilium namespace pods using the security_bprm_check LSM hook with a matchArgs selector.
**7. Cluster Mesh Global Service:** Create a global service using the service.cilium.io/global=true annotation and verify that the endpoint slice count reflects multi-cluster backend awareness.
**8. XDP Drop Program Discovery:** Find the flag hidden in a pod annotation after an XDP eBPF program loads and annotates the pod with its benchmark results.

---

## Suggested Learning Order

```
Module 1: eBPF Networking Primer: BPF Maps, XDP, TC Hooks, and the Verifier
  ↓
Module 2: Cilium Architecture: Agent, Operator, BPF Datapath, and Hubble
  ↓
Module 3: Network Policies: L3/L4/L7, FQDN, Identity, and toServices
  ↓
Module 4: Hubble Observability: Flows, Metrics, Golden Signals, and Relay
  ↓
Module 5: BGP & Load Balancing: BGP Control Plane, LB-IPAM, and L2 Announcements
  ↓
Module 6: Multicluster Mesh: Cilium Cluster Mesh, Global Services, and Cross-Cluster Routing
  ↓
Module 7: Tetragon Runtime Security: Tracing Policies, LSM Hooks, and Process Monitoring
  ↓
Module 8: Cilium Service Mesh: Sidecar-Free mTLS, Envoy Integration, and Gateway API
  ↓
Challenge 1: L7 HTTP Policy Enforcement
  ↓
Challenge 2: Hubble Flow Analysis
  ↓
Challenge 3: FQDN-Based Egress Policy
  ↓
Challenge 4: Identity-Based Service Isolation
  ↓
Challenge 5: Hubble Metrics for Golden Signals
  ↓
Challenge 6: Tetragon Exec Monitor
  ↓
Challenge 7: Cluster Mesh Global Service
  ↓
Challenge 8: XDP Drop Program Discovery
```

> **Track your progress** using the platform — solved challenges show a checkmark on the course page, and each module page shows "Module X of Y" so you always know where you are.
