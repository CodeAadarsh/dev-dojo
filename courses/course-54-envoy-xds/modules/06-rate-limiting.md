# Rate Limiting

Circuit breaking protects upstreams from too many concurrent requests. Rate limiting protects them from too many requests **over time** — a different concern. A burst of 1000 requests can all arrive simultaneously within the circuit breaker thresholds but still overwhelm a service designed for 100 req/s sustained. This module covers Envoy's two rate limiting models: local rate limiting (single Envoy instance, no coordination) and global rate limiting (all Envoy instances coordinate via the ratelimit service).

---

## 1. Why Global vs Local

**Local rate limiting** runs entirely in the Envoy process. Each Envoy instance independently enforces its limit. With 10 Envoy replicas each allowing 10 req/s, the upstream sees 100 req/s — but no single Envoy instance knows about the others. This is acceptable for per-connection limits but useless for per-user or per-API-key global quotas.

**Global rate limiting** requires all Envoy instances to consult a central state store (the ratelimit service, backed by Redis). When one Envoy instance increments the counter, all others see it. With 10 Envoy replicas and a 10 req/s global limit, only 10 requests per second reach the upstream regardless of which Envoy each came through.

---

## 2. The ratelimit Service Architecture

The ratelimit service is a standalone gRPC server (`envoyproxy/ratelimit`) backed by Redis. Envoy calls it synchronously via the rate limit HTTP filter before forwarding each request.

```
Client → Envoy (HTTP filter: RateLimit)
              │
              ▼ (gRPC call: ShouldRateLimit)
         ratelimit service
              │
              ▼
           Redis
              │
              ▼ (response: OK or OVER_LIMIT)
         Envoy
              │  OVER_LIMIT → 429
              │  OK → continue to router
              ▼
           Upstream
```

The ratelimit service is stateless (all state in Redis). You can run multiple ratelimit replicas — Envoy connects to any of them via a load balanced cluster.

---

## 3. Descriptors

The ratelimit service uses **descriptors** to identify what to rate limit. A descriptor is a list of key-value pairs extracted from the request by Envoy and sent to the ratelimit service:

```
Descriptor: [("remote_address", "1.2.3.4"), ("path", "/api/v1/search")]
```

The ratelimit service matches this against configured rules. The match is hierarchical — it tries the most specific (longest) descriptor first, then shorter prefixes.

Envoy extracts descriptors via **rate limit actions** on the route:

```yaml
routes:
  - match:
      prefix: "/api/"
    route:
      cluster: api_cluster
      rate_limits:
        - actions:
            - remote_address: {}  # client IP
        - actions:
            - request_headers:
                header_name: "x-api-key"
                descriptor_key: "api_key"
        - actions:
            - generic_key:
                descriptor_value: "api_endpoint"
            - request_headers:
                header_name: ":path"
                descriptor_key: "path"
```

Each action group produces a separate descriptor. The first group produces `[("remote_address", "1.2.3.4")]`. The second produces `[("api_key", "key-abc")]`. The third produces `[("generic_key", "api_endpoint"), ("path", "/api/v1/search")]`. All three descriptors are sent to the ratelimit service in a single `ShouldRateLimit` call.

---

## 4. ratelimit Service Config

The ratelimit service config (a YAML file mounted into the container) defines the limits for each descriptor pattern:

```yaml
domain: api_domain
descriptors:
  - key: remote_address
    rate_limit:
      unit: MINUTE
      requests_per_unit: 60
  - key: api_key
    rate_limit:
      unit: MINUTE
      requests_per_unit: 1000
    descriptors:
      - key: api_key
        value: "free-tier-key"
        rate_limit:
          unit: MINUTE
          requests_per_unit: 10
  - key: generic_key
    value: api_endpoint
    descriptors:
      - key: path
        value: "/api/v1/search"
        rate_limit:
          unit: MINUTE
          requests_per_unit: 100
```

This config says:
- Any IP address: 60 req/min
- Any api_key: 1000 req/min; but specifically `free-tier-key`: 10 req/min
- Requests to `/api/v1/search`: 100 req/min globally

The ratelimit service applies **all** matching rules. If a request matches two rules (e.g., IP limit and API key limit), **both** counters are checked. The request is blocked if **any** matching limit is exceeded.

---

## 5. Local Rate Limiting Filter

The local rate limit filter enforces a token bucket algorithm per-listener (or per-route). It does not require an external service:

```yaml
http_filters:
  - name: envoy.filters.http.local_ratelimit
    typed_config:
      "@type": type.googleapis.com/envoy.extensions.filters.http.local_ratelimit.v3.LocalRateLimit
      stat_prefix: local_rate_limiter
      token_bucket:
        max_tokens: 1000
        tokens_per_fill: 100
        fill_interval: 1s
      filter_enabled:
        runtime_key: local_rate_limit_enabled
        default_value:
          numerator: 100
          denominator: HUNDRED
      filter_enforced:
        runtime_key: local_rate_limit_enforced
        default_value:
          numerator: 100
          denominator: HUNDRED
      response_headers_to_add:
        - append: false
          header:
            key: x-local-rate-limit
            value: "true"
```

**Token bucket semantics:**
- Bucket starts full at `max_tokens`
- Each request consumes one token
- Every `fill_interval`, `tokens_per_fill` tokens are added (up to `max_tokens`)
- If the bucket is empty when a request arrives, the request is rejected with 429

This config allows bursts of up to 1000 requests, then sustained 100 req/s.

The local rate limiter can also be applied per-route via `typed_per_filter_config`, overriding the global limit for specific routes:

```yaml
routes:
  - match:
      prefix: "/health"
    route:
      cluster: backend
    typed_per_filter_config:
      envoy.filters.http.local_ratelimit:
        "@type": type.googleapis.com/envoy.extensions.filters.http.local_ratelimit.v3.LocalRateLimit
        stat_prefix: health_rate_limiter
        token_bucket:
          max_tokens: 10000
          tokens_per_fill: 1000
          fill_interval: 1s
```

---

## 6. Token Bucket vs Sliding Window

The ratelimit service implements **fixed window counting** (increment counter; reset at window boundary) by default. Some Redis ratelimit implementations use **sliding window** (keep a sorted set of request timestamps, count entries in the last N seconds).

| Algorithm | Implementation | Behavior at window boundary |
|-----------|---------------|---------------------------|
| Fixed window | Redis INCR + EXPIRE | Burst allowed at window boundary: 60 req at :59 + 60 req at :01 = 120 req in 2 seconds |
| Sliding window | Redis ZADD + ZRANGEBYSCORE | Smooth: always counts exactly the last N seconds; no burst at boundary |
| Token bucket | In-memory (local filter) | Allows burst up to `max_tokens`, then smooth `tokens_per_fill` per fill interval |

The envoyproxy/ratelimit service uses fixed window by default. For strict per-second enforcement with no boundary burst, use sliding window (available via `local_cache_size` and Redis `ZADD`-based implementations).

---

## 7. Response Headers

Envoy adds rate limit response headers when requests are limited:

| Header | Value |
|--------|-------|
| `x-ratelimit-limit` | Configured limit |
| `x-ratelimit-remaining` | Remaining requests in current window |
| `x-ratelimit-reset` | Seconds until window resets |

Configure these in the ratelimit filter:
```yaml
enable_x_ratelimit_headers: DRAFT_VERSION_03
```

---

## Debugging

| Symptom | Where to check |
|---------|---------------|
| All requests getting 429 despite low traffic | Check ratelimit service config — is `domain` matching between Envoy and ratelimit service? |
| Global limit not working (each Envoy has independent counter) | Confirm Envoy is using global `ratelimit` filter, not local `local_ratelimit` filter |
| ratelimit service not reachable → all requests allowed | `failure_mode_deny: false` (expected); switch to `true` for strict enforcement |
| Rate limit applies to wrong traffic | Check descriptor extraction: does `generic_key.descriptor_value` match the ratelimit service config key? |

```bash
# Check if rate limit service received the request
kubectl logs -n dojo-envoy ratelimit-pod | grep "cache lookup"
# Check Envoy rate limit stats
kubectl exec -n dojo-envoy envoy-pod -- wget -qO- localhost:9901/stats | grep ratelimit
```

---

## Checkpoint

**1. What is the core difference between local and global rate limiting? Give a concrete scenario where local rate limiting would fail to protect a backend.**

Local: each Envoy enforces its own independent counter. Global: all Envoys share a Redis-backed counter via the ratelimit service. Failure scenario: a user has an API key with a 10 req/s limit enforced by 5 Envoy replicas each with local rate limiting set to 10 req/s. The user can send 10 req/s to each Envoy = 50 req/s total to the backend — 5x the intended limit.

**2. Explain the descriptor model. What does Envoy send to the ratelimit service, and how does the ratelimit service match it?**

Envoy extracts one or more descriptors from each request via rate limit actions (remote_address, request_headers, generic_key). Each descriptor is a list of key-value pairs. These are sent in the `ShouldRateLimit` gRPC call. The ratelimit service matches descriptors against its config hierarchically — most specific (longest key-value chain) first. All matching rules are checked; if any limit is exceeded, the request is blocked.

**3. What is the token bucket algorithm? What do `max_tokens`, `tokens_per_fill`, and `fill_interval` control?**

Token bucket maintains a counter. Each request consumes one token; if the bucket is empty, the request is rejected. Every `fill_interval`, `tokens_per_fill` tokens are added, capped at `max_tokens`. `max_tokens` controls the allowed burst size. `tokens_per_fill / fill_interval` controls the sustained throughput rate. Example: max_tokens=100, tokens_per_fill=10, fill_interval=1s means: bursts up to 100 requests, then sustained 10 req/s.

**4. What is the fixed-window boundary burst problem? How does sliding window solve it?**

Fixed window resets its counter at the window boundary. A client can make 60 requests at :59 (end of window 1) and 60 requests at :01 (start of window 2) — 120 requests in 2 seconds despite a 60 req/min limit. Sliding window maintains a time-stamped log of requests and always counts only those within the last N seconds — there is no boundary to exploit, so the burst is impossible.

**5. When should you set `failure_mode_deny: true` vs `false` on the ratelimit filter?**

`false` (fail open): if the ratelimit service is unreachable, requests pass through. Use for traffic where availability is more important than strict rate limit enforcement — e.g., user-facing APIs where a brief ratelimit service outage should not cause a user-visible outage. `true` (fail closed): if the ratelimit service is unreachable, requests are blocked with 429. Use for financial APIs, abuse-critical endpoints, or any path where unbounded traffic during an outage is worse than a brief service disruption.

➡ Next up: **Envoy WASM Filters** — proxy-wasm ABI, writing a filter in Rust/Go, and deploying via EnvoyFilter.
