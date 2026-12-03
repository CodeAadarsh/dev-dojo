# Envoy Proxy & xDS Deep Dive — Learning Path & Syllabus

> **Difficulty:** Advanced  
> **Estimated time:** 22-30 h  
> **Prerequisites:** course-07 Networking & Service Mesh (HTTP fundamentals, L4/L7 proxies), kubectl and kind cluster experience, Basic Go or Rust reading ability (for WASM module), Familiarity with gRPC and Protocol Buffers  
> **Topics:** envoy, proxy, service-mesh, xds, networking

---

## About This Course

Go from Envoy user to Envoy author. Eight modules drill every internal: the listener → filter chain → cluster → endpoint pipeline and worker-thread model; the full xDS API surface (LDS, RDS, CDS, EDS, ADS) with state-of-the-world vs delta modes and control-plane design tradeoffs; the HTTP filter chain and why filter order determines correctness; circuit breaking thresholds and outlier detection ejection mechanics; global rate limiting with the ratelimit service and its descriptor model; writing a WASM filter against the proxy-wasm ABI and deploying it via EnvoyFilter; and the Kubernetes Gateway API with Envoy Gateway. Eight challenges validate each layer against a live kind cluster, covering EDS dynamic discovery, circuit-breaker stat checks, 429 rate-limit proofs, Lua header injection, WASM filter deployment, outlier-ejection counters, HTTPRoute acceptance conditions, and access-log forensics.

---

## Modules

This course has **8 guided reading modules**. Work through them in order — each ends with a Checkpoint section to test your understanding before moving on.

### Module 01: Envoy Architecture

Envoy runs in production at Lyft, Google, Microsoft, and Uber handling millions of RPS. It is the data-plane component in Istio, AWS App Mesh, and Consul Connect. The reason it won: a threading model that avoids lock contention, a hot-restart mechanism that eliminates downtime during upgrades, and a programmatic xDS API that lets a control plane push routing updates in milliseconds. This module maps every component from the kernel socket to the upstream endpoint.

### Module 02: Listeners, Routes & Clusters: The xDS API Surface

Envoy's static config (a YAML file baked into a Pod) is a liability in a microservices cluster: every routing change requires a pod restart, every new service needs a manual config update. The xDS API replaces static config with a streaming gRPC protocol where a **control plane** pushes updates to Envoy in milliseconds without restarting. This module covers the four discovery services that compose the xDS API: LDS, RDS, CDS, and EDS.

### Module 03: HTTP Filter Chain

The HTTP filter chain is the ordered list of L7 filters that runs inside the HTTP Connection Manager between the parsed request arriving and the router forwarding it to an upstream. Order determines correctness: an authentication filter must run before a caching filter, and a rate-limit filter must run before the router. This module dissects each built-in filter, explains ordering constraints, and shows how extension filters (Lua, WASM) integrate into the chain.

### Module 04: xDS API: gRPC Transport, ADS, and Control Plane Design

The xDS API is the protocol that separates Envoy from its configuration source. Without xDS, Envoy is just a proxy that reads a YAML file. With xDS, Envoy becomes a programmable data plane that a control plane drives in real time. This module covers the gRPC wire protocol, the aggregated discovery service (ADS) pattern, state-of-the-world vs delta modes, and what a production control plane must implement.

### Module 05: Circuit Breaking & Outlier Detection

A microservice that starts returning slow responses or errors should be isolated — not just retried — before it cascades a failure across the entire call graph. Envoy provides two complementary mechanisms: **circuit breaking** (a static threshold that limits how much load you send) and **outlier detection** (a dynamic mechanism that ejects unhealthy endpoints based on observed error rates). This module covers both, their interaction, and the panic threshold that overrides them when the cluster is globally degraded.

### Module 06: Rate Limiting

Circuit breaking protects upstreams from too many concurrent requests. Rate limiting protects them from too many requests **over time** — a different concern. A burst of 1000 requests can all arrive simultaneously within the circuit breaker thresholds but still overwhelm a service designed for 100 req/s sustained. This module covers Envoy's two rate limiting models: local rate limiting (single Envoy instance, no coordination) and global rate limiting (all Envoy instances coordinate via the ratelimit service).

### Module 07: Envoy WASM Filters

The Lua filter covers simple header manipulation. The ExtAuthz filter covers policy enforcement via an external call. Neither is suitable for complex, stateful, low-latency request transformations that need to run in-process without an external hop. That is the niche for WebAssembly (WASM) filters: custom logic compiled to a sandboxed bytecode format, running inside the Envoy process at near-native speed, written in any language with a proxy-wasm SDK.

### Module 08: Gateway API & Envoy Gateway

Kubernetes Ingress has been the standard for HTTP routing since 2015, but it was designed for a simple use case: expose a Service on a path. Modern requirements — traffic weighting, header-based routing, cross-namespace backends, protocol-specific routing (gRPC, TLS passthrough) — required vendor-specific annotations that differ across every implementation. The Kubernetes Gateway API is the successor: a first-class API with explicit role separation, rich routing semantics, and extensibility designed from the start.

---

## Challenges

This course has **8 hands-on challenges**. Each challenge plants a scenario in your terminal; you investigate and capture the flag.

| # | Challenge | Difficulty | Type | Est. | Points |
|---|-----------|-----------|------|------|--------|
| 1 | EDS Dynamic Cluster Discovery | Hard | verifier | 45 min | 50 pts |
| 2 | Circuit Breaker: Trigger the Overflow | Hard | verifier | 40 min | 50 pts |
| 3 | Global Rate Limit: 10 req/min | Insane | verifier | 60 min | 100 pts |
| 4 | Lua Filter: Inject x-request-id | Medium | verifier | 25 min | 30 pts |
| 5 | WASM Filter: Deploy Path Logger | Insane | verifier | 60 min | 100 pts |
| 6 | Outlier Detection: Eject the Bad Endpoint | Hard | verifier | 35 min | 50 pts |
| 7 | Gateway API: HTTPRoute with Two Backends | Hard | verifier | 45 min | 50 pts |
| 8 | Access Log Forensics: Find the Flag | Medium | discovery | 20 min | 30 pts |

### Challenge Objectives

**1. EDS Dynamic Cluster Discovery:** Convert a statically-configured Envoy cluster to EDS dynamic discovery by deploying a go-control-plane xDS server and pointing Envoy's cluster definition at it.
**2. Circuit Breaker: Trigger the Overflow:** Configure Envoy circuit_breakers thresholds on a cluster so that sending 3 consecutive requests when max_pending_requests=1 causes upstream_rq_pending_overflow to increment.
**3. Global Rate Limit: 10 req/min:** Wire Envoy's HTTP rate limit filter to the envoyproxy/ratelimit service with a 10 req/min descriptor; prove the 11th request in the same minute returns 429.
**4. Lua Filter: Inject x-request-id:** Write a Lua filter that adds x-request-id to any request missing it; verify by checking the echo-server backend receives the header.
**5. WASM Filter: Deploy Path Logger:** Build a proxy-wasm filter (using provided Go source + Makefile) that logs the request path, deploy it to Envoy via a ConfigMap volume mount, and verify via /stats.
**6. Outlier Detection: Eject the Bad Endpoint:** Configure outlier detection on a cluster with one bad endpoint returning 500; send enough requests to trigger ejection; verify via Envoy stats.
**7. Gateway API: HTTPRoute with Two Backends:** Install Envoy Gateway, create a Gateway + HTTPRoute routing /api to one backend and /web to another, and verify HTTPRoute status conditions are Accepted=True.
**8. Access Log Forensics: Find the Flag:** Configure Envoy's access log format to include x-request-id; make a request with a specific x-request-id header value that contains the hidden flag; extract it from kubectl logs.

---

## Suggested Learning Order

```
Module 1: Envoy Architecture
  ↓
Module 2: Listeners, Routes & Clusters: The xDS API Surface
  ↓
Module 3: HTTP Filter Chain
  ↓
Module 4: xDS API: gRPC Transport, ADS, and Control Plane Design
  ↓
Module 5: Circuit Breaking & Outlier Detection
  ↓
Module 6: Rate Limiting
  ↓
Module 7: Envoy WASM Filters
  ↓
Module 8: Gateway API & Envoy Gateway
  ↓
Challenge 1: EDS Dynamic Cluster Discovery
  ↓
Challenge 2: Circuit Breaker: Trigger the Overflow
  ↓
Challenge 3: Global Rate Limit: 10 req/min
  ↓
Challenge 4: Lua Filter: Inject x-request-id
  ↓
Challenge 5: WASM Filter: Deploy Path Logger
  ↓
Challenge 6: Outlier Detection: Eject the Bad Endpoint
  ↓
Challenge 7: Gateway API: HTTPRoute with Two Backends
  ↓
Challenge 8: Access Log Forensics: Find the Flag
```

> **Track your progress** using the platform — solved challenges show a checkmark on the course page, and each module page shows "Module X of Y" so you always know where you are.
