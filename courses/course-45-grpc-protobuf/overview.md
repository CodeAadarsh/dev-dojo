# gRPC, Protobuf & API Design — Learning Path & Syllabus

> **Difficulty:** Intermediate → Advanced  
> **Estimated time:** 16-22 h  
> **Prerequisites:** Go toolchain 1.21+, Familiarity with HTTP and REST APIs, Course 22 (Go Cloud-Native) recommended, Course 7 (Networking & Mesh) for the final module  
> **Topics:** grpc, protobuf, api-design, http2, go, microservices

---

## About This Course

Go from protobuf's binary wire format to production-grade gRPC: decode varint by hand, map RPCs to HTTP/2 streams, implement all four streaming modes, build interceptor chains for auth/tracing/deadlines, design resource-oriented APIs with proper versioning and error models, and run gRPC through Envoy/Istio. The pitch throughout is expert — the same path Google took from Stubby to open-source gRPC, now carrying ~10^10 RPCs/second at scale.

---

## Modules

This course has **7 guided reading modules**. Work through them in order — each ends with a Checkpoint section to test your understanding before moving on.

### Module 01: Protobuf Wire Format: Reading Binary

> Google's RPC infrastructure processes roughly 10^10 RPCs per second across all services — Ads, Search, YouTube, Maps. The underlying serialization is not JSON. It's protobuf, a binary format where every byte counts and field names never touch the wire. When a byte stream is corrupted, truncated, or misunderstood, the engineers who can read it raw are the ones who debug it in minutes rather than hours.

### Module 02: gRPC Over HTTP/2

> Dropbox migrated its internal RPC infrastructure from a bespoke HTTP/JSON system to gRPC and reported a 70% reduction in CPU overhead for serialization and an order-of-magnitude reduction in connection count. The key was not just protobuf — it was HTTP/2 multiplexing. Under HTTP/1.1, each concurrent RPC needed its own TCP connection. With HTTP/2, thousands of concurrent RPCs run over a single connection, each on its own stream.

### Module 03: The Four RPC Types

> Netflix's API gateway handles millions of RPCs per second across dozens of service types. Recommendation fetches are unary. User session events are client-streaming (a client sends bursts of events, the server acknowledges them in aggregate). Real-time feed updates are server-streaming (the server pushes content as it's available). Collaborative editing features are bidirectional (each participant streams edits; the server streams merged state back). The right streaming mode is not about preference — it's about the data flow pattern.

### Module 04: Interceptors, Deadlines, and Metadata

> Uber's Go microservices framework includes a standard interceptor stack for every gRPC service: auth token validation, request logging, OpenTelemetry trace propagation, circuit breaking, and rate limiting. All of this runs before the handler sees the request. The handler contains only business logic. This separation — cross-cutting concerns in interceptors, domain logic in handlers — is what makes a 200-service fleet maintainable.

### Module 05: Resilience, Retries, and Load Balancing in gRPC

> At Uber, every trip request flows through hundreds of gRPC hops. A single unretried transient failure multiplied by the fan-out of a large microservices graph would cause cascading 5xx spikes. The retry policy, hedging, and client-side load balancing baked into gRPC's service config are what make that graph resilient without burdening every application team with custom retry logic.

### Module 06: Schema Evolution and API Design

> At Stripe, the payment API has been backward-compatible since 2011. Fields added, never removed; parameters deprecated over years, never deleted overnight. The discipline that makes this possible is the same one that makes protobuf forward-compatible: a strict contract between field numbers and wire meaning, never broken. When Google published the AIP (API Improvement Proposals) framework internally, the central rule was "field numbers are forever" — a lesson learned from millions of daily API calls that would break silently if that rule were violated.

### Module 07: gRPC in Production

> Netflix routes ~10 billion API calls per day. Dropbox migrated hundreds of internal services from HTTP/JSON to gRPC and reported 2–10x bandwidth reduction. Slack uses gRPC for its mobile API. What unites these deployments is not just the choice of protocol — it's the operational layer: health checking, reflection, observability, load testing, and routing through service meshes. This module covers what a gRPC service looks like in a production cluster.

---

## Challenges

This course has **8 hands-on challenges**. Each challenge plants a scenario in your terminal; you investigate and capture the flag.

| # | Challenge | Difficulty | Type | Est. | Points |
|---|-----------|-----------|------|------|--------|
| 1 | Decode the Wire: Protobuf by Hand | Medium | discovery | 25 min | 25 pts |
| 2 | First gRPC Service: Unary Echo | Easy | verifier | 25 min | 20 pts |
| 3 | Server Streaming: Watch Feed | Medium | verifier | 35 min | 30 pts |
| 4 | Deadline Propagation Across Hops | Hard | verifier | 60 min | 50 pts |
| 5 | Unary Interceptor: Bearer Token Auth | Medium | verifier | 35 min | 30 pts |
| 6 | Schema Evolution: Safe vs Breaking | Hard | verifier | 45 min | 40 pts |
| 7 | Bidirectional Streaming: Chat Echo | Hard | verifier | 60 min | 50 pts |
| 8 | gRPC-Gateway: REST Transcoding | Medium | verifier | 45 min | 35 pts |

### Challenge Objectives

**1. Decode the Wire: Protobuf by Hand:** Given a raw protobuf byte sequence, decode the field tags, wire types, and values by hand to extract the hidden flag string.
**2. First gRPC Service: Unary Echo:** Implement a unary EchoService from a provided .proto; the verifier calls it with edge cases and checks the response contract.
**3. Server Streaming: Watch Feed:** Implement a server-streaming Watch RPC that emits N ordered events and closes cleanly; the verifier asserts ordering, count, and proper stream termination.
**4. Deadline Propagation Across Hops:** Wire a three-hop A→B→C call chain so that A's deadline propagates to C; the verifier injects a slow C and asserts DEADLINE_EXCEEDED surfaces correctly with no goroutine leak.
**5. Unary Interceptor: Bearer Token Auth:** Add a server-side unary interceptor that enforces a bearer token in gRPC metadata; unauthenticated calls must return UNAUTHENTICATED, valid calls must pass through.
**6. Schema Evolution: Safe vs Breaking:** Given an old and proposed new .proto, identify exactly which 3 of 6 candidate changes are breaking; the verifier checks your answers file and unlocks the flag.
**7. Bidirectional Streaming: Chat Echo:** Implement a bidi-streaming chat echo with proper concurrent send/recv goroutines; the verifier runs two clients concurrently and asserts message fan-out and clean shutdown.
**8. gRPC-Gateway: REST Transcoding:** Add grpc-gateway HTTP annotations so GET /v1/items/{id} maps to the GetItem RPC; the verifier calls both the REST and gRPC endpoints and asserts parity.

---

## Suggested Learning Order

```
Module 1: Protobuf Wire Format: Reading Binary
  ↓
Module 2: gRPC Over HTTP/2
  ↓
Module 3: The Four RPC Types
  ↓
Module 4: Interceptors, Deadlines, and Metadata
  ↓
Module 5: Resilience, Retries, and Load Balancing in gRPC
  ↓
Module 6: Schema Evolution and API Design
  ↓
Module 7: gRPC in Production
  ↓
Challenge 1: Decode the Wire: Protobuf by Hand
  ↓
Challenge 2: First gRPC Service: Unary Echo
  ↓
Challenge 3: Server Streaming: Watch Feed
  ↓
Challenge 4: Deadline Propagation Across Hops
  ↓
Challenge 5: Unary Interceptor: Bearer Token Auth
  ↓
Challenge 6: Schema Evolution: Safe vs Breaking
  ↓
Challenge 7: Bidirectional Streaming: Chat Echo
  ↓
Challenge 8: gRPC-Gateway: REST Transcoding
```

> **Track your progress** using the platform — solved challenges show a checkmark on the course page, and each module page shows "Module X of Y" so you always know where you are.
