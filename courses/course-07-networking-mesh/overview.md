# Networking & Service Mesh — Learning Path & Syllabus

> **Difficulty:** Advanced → Insane  
> **Estimated time:** 14–18 h  
> **Prerequisites:** Course 1, Course 5 helpful, A Calico-enabled cluster for NetworkPolicy enforcement  
> **Topics:** networking, cni, gateway-api, istio, mtls, networkpolicy

---

## About This Course

How packets really move: CNI internals, kube-proxy, CoreDNS, the Gateway API & Ingress, service mesh (Istio/Linkerd) with mTLS and traffic shifting / canary, and NetworkPolicy in depth — with Calico for real enforcement on kind.

---

## Modules

This course has **6 guided reading modules**. Work through them in order — each ends with a Checkpoint section to test your understanding before moving on.

### Module 01: CNI & the Pod Network

> **Module 01 · Course 07** — Pods communicate as if they're on a flat L3 network: no NAT between pods on the same node, no NAT between pods on different nodes. That model doesn't happen by magic; a CNI plugin wires it, and understanding *how* is what lets you debug anything from a stuck `ContainerCreating` to silent packet drops under high load.

### Module 02: Services, kube-proxy & DNS

> **Module 02 · Course 07** — A ClusterIP is a virtual IP that exists in no interface, on no NIC. kube-proxy makes it real by writing iptables DNAT chains on every node that transparently rewrite the destination of every packet headed for the VIP. CoreDNS makes those VIPs discoverable by name. Understanding both layers — plus the EndpointSlice machinery that bridges them — is what separates engineers who "add a Service" from engineers who diagnose why traffic silently drops after a rollout.

### Module 03: Ingress & the Gateway API

> **Module 03 · Course 07** — Ingress has been Kubernetes' L7 entry point since 1.2 and remains how most clusters expose HTTP services today. The Gateway API is its successor: role-separated, multi-tenant by design, and now stable (v1 since Kubernetes 1.28). You need both — most clusters you inherit run Ingress; most you design from scratch should use Gateway API. The debugging overlap is 80% identical, and the remaining 20% is where teams get burned crossing them up.

### Module 04: NetworkPolicy in Depth

> **Module 04 · Course 07** — By default, every pod in your cluster can talk to every other pod, across any namespace, on any port. That's the default-allow model, and it's lateral-movement paradise. This module explains how to lock it down, why the semantics are additive-only, and why most NetworkPolicy tutorials on the internet are quietly wrong because the CNI they used doesn't enforce anything.

### Module 05: Service Mesh: Istio & Linkerd

> **Module 05 · Course 07** — NetworkPolicy lets you say "pod A may talk to pod B on port 8080." A service mesh lets you say "only requests from pods holding a valid SPIFFE certificate issued by my CA, carrying a JWT from my IdP, may reach that endpoint — with 3 retries on 5xx, a 5-second timeout, and a full latency histogram on every call." Different level of granularity entirely. This module covers why you'd reach for a mesh, how the sidecar and ambient models work, what mTLS actually does between proxies, and the failure modes that will ruin your day.

### Module 06: Traffic Management

> **Module 06 · Course 07** — A new binary lands. You need to send 5% of live traffic to it, watch the error rate, and roll back in under 30 seconds if anything goes wrong. Without a mesh: re-deploy, fiddle with Service selectors, pray. With a mesh: edit a percentage in a YAML file and apply it. This module covers the Istio primitives — VirtualService, DestinationRule, and the Gateway API alternative — that make canary releases, circuit breakers, and chaos testing a configuration problem instead of a code problem.

---

## Challenges

This course has **6 hands-on challenges**. Each challenge plants a scenario in your terminal; you investigate and capture the flag.

| # | Challenge | Difficulty | Type | Est. | Points |
|---|-----------|-----------|------|------|--------|
| 1 | Gateway API: Route Traffic the Right Way | Hard | verifier | 35 min | 25 pts |
| 2 | Default Deny, Then Allow | Hard | verifier | 35 min | 25 pts |
| 3 | DNS Resolves, Endpoints Don't Lie | Medium | verifier | 25 min | 20 pts |
| 4 | Strict mTLS Enforcement | Hard | verifier | 30 min | 30 pts |
| 5 | Canary Traffic Split | Hard | verifier | 35 min | 30 pts |
| 6 | Egress Lockdown | Hard | verifier | 30 min | 25 pts |

### Challenge Objectives

**1. Gateway API: Route Traffic the Right Way:** Move beyond Ingress: install Gateway API CRDs, define a Gateway and an HTTPRoute, and prove the route wires correctly to your Service backend.
**2. Default Deny, Then Allow:** Implement the zero-trust networking baseline: default-deny all ingress to a namespace, then carve out exactly one allow rule so only the frontend tier can reach the backend.
**3. DNS Resolves, Endpoints Don't Lie:** Diagnose a broken Service where DNS resolves but connections timeout — the classic selector/port mismatch — using kubectl get endpoints and a netshoot pod.
**4. Strict mTLS Enforcement:** Lock down a namespace to Strict mTLS — no plaintext traffic allowed in or out — using a PeerAuthentication policy.
**5. Canary Traffic Split:** Author an Istio VirtualService + DestinationRule that splits traffic 90 % to v1 and 10 % to v2, then prove the weighted routes are correct with the verifier.
**6. Egress Lockdown:** Author a default-deny-all-egress NetworkPolicy for dojo-egress, then carve out exactly the holes you need: DNS (UDP+TCP/53) to kube-system and one specific external destination.

---

## Suggested Learning Order

```
Module 1: CNI & the Pod Network
  ↓
Module 2: Services, kube-proxy & DNS
  ↓
Module 3: Ingress & the Gateway API
  ↓
Module 4: NetworkPolicy in Depth
  ↓
Module 5: Service Mesh: Istio & Linkerd
  ↓
Module 6: Traffic Management
  ↓
Challenge 1: Gateway API: Route Traffic the Right Way
  ↓
Challenge 2: Default Deny, Then Allow
  ↓
Challenge 3: DNS Resolves, Endpoints Don't Lie
  ↓
Challenge 4: Strict mTLS Enforcement
  ↓
Challenge 5: Canary Traffic Split
  ↓
Challenge 6: Egress Lockdown
```

> **Track your progress** using the platform — solved challenges show a checkmark on the course page, and each module page shows "Module X of Y" so you always know where you are.
