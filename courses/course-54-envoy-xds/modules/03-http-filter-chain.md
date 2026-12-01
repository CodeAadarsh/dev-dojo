# HTTP Filter Chain

The HTTP filter chain is the ordered list of L7 filters that runs inside the HTTP Connection Manager between the parsed request arriving and the router forwarding it to an upstream. Order determines correctness: an authentication filter must run before a caching filter, and a rate-limit filter must run before the router. This module dissects each built-in filter, explains ordering constraints, and shows how extension filters (Lua, WASM) integrate into the chain.

---

## 1. The Chain Mental Model

```
Downstream Request
      │
      ▼
[HTTP Filter 1]  ← runs first on request; last on response
      │
      ▼
[HTTP Filter 2]
      │
      ▼
      ...
      │
      ▼
[Router]  ← always last; forwards request to cluster
      │
      ▼
Upstream
      │
      ▼
[Router]  ← response travels back up in reverse filter order
      │
      ▼
      ...
      │
      ▼
[HTTP Filter 2]  ← runs last on response
      │
      ▼
[HTTP Filter 1]  ← runs first on response
      │
      ▼
Downstream Response
```

Request path: filters execute in list order. Response path: filters execute in **reverse** list order. A filter that modifies a response header must be positioned so it runs correctly in both directions.

---

## 2. The Router Filter

The router filter is mandatory and must be last. It:
- Selects the upstream cluster (via route matching)
- Initiates the upstream connection from the pool
- Copies request headers to the upstream
- Streams the request body
- Copies response headers and body back downstream

The router also handles **retries** (configured on the route), **timeouts**, **hedging** (send parallel requests on timeout), and **internal redirects** (follow a 3xx from the upstream transparently).

```yaml
http_filters:
  - name: envoy.filters.http.router
    typed_config:
      "@type": type.googleapis.com/envoy.extensions.filters.http.router.v3.Router
      suppress_envoy_headers: false  # adds x-envoy-* headers by default
```

Setting `suppress_envoy_headers: true` removes the `x-envoy-upstream-service-time`, `x-envoy-decorator-operation` and other Envoy-added headers from responses — useful when you don't want to expose internal metadata to external clients.

---

## 3. Header Manipulation

Header manipulation does not require a filter — it is a built-in feature of the route and virtual host config. You can add, modify, or remove request/response headers at the route, virtual host, or weighted cluster level:

```yaml
virtual_hosts:
  - name: api
    domains: ["*"]
    request_headers_to_add:
      - header:
          key: "x-forwarded-host"
          value: "%REQ(:AUTHORITY)%"
        keep_empty_value: false
    request_headers_to_remove:
      - "x-internal-only"
    response_headers_to_add:
      - header:
          key: "x-content-type-options"
          value: "nosniff"
        append: false
    routes:
      - match:
          prefix: "/"
        route:
          cluster: backend
          request_headers_to_add:
            - header:
                key: "x-route-name"
                value: "default-route"
              append: false
```

Header values support **command operators** for dynamic substitution: `%REQ(header-name)%`, `%RESP(header-name)%`, `%START_TIME%`, `%UPSTREAM_REMOTE_ADDRESS%`, and others. These are evaluated per-request.

---

## 4. CORS Filter

The CORS filter handles browser pre-flight requests and adds `Access-Control-*` response headers. It runs **before** the router so pre-flight `OPTIONS` requests return a synthetic response without hitting the upstream.

```yaml
http_filters:
  - name: envoy.filters.http.cors
    typed_config:
      "@type": type.googleapis.com/envoy.extensions.filters.http.cors.v3.CorsPolicy

# CORS policy on the virtual host (overrides filter defaults)
virtual_hosts:
  - name: api
    domains: ["api.example.com"]
    typed_per_filter_config:
      envoy.filters.http.cors:
        "@type": type.googleapis.com/envoy.extensions.filters.http.cors.v3.CorsPolicy
        allow_origin_string_match:
          - safe_regex:
              regex: "https://.*\\.example\\.com"
        allow_methods: "GET, POST, PUT, DELETE, OPTIONS"
        allow_headers: "content-type, authorization"
        expose_headers: "x-request-id"
        max_age: "86400"
        allow_credentials: true
```

If the CORS filter is in the chain but no policy is configured on the virtual host, it is a no-op — it passes the request through without adding any headers.

---

## 5. Rate Limit Filter

The rate limit filter integrates with an external rate limit service (see module 6 for the full RLS setup). It calls the RLS synchronously during request processing; if the RLS says limit exceeded, the filter returns 429 without forwarding to the upstream.

```yaml
http_filters:
  - name: envoy.filters.http.ratelimit
    typed_config:
      "@type": type.googleapis.com/envoy.extensions.filters.http.ratelimit.v3.RateLimit
      domain: "api_domain"
      failure_mode_deny: false  # if RLS is unreachable, allow (fail open) or deny (fail closed)
      rate_limit_service:
        grpc_service:
          envoy_grpc:
            cluster_name: rate_limit_cluster
        transport_api_version: V3
```

**Failure mode** is an operational decision: `failure_mode_deny: false` (fail open) means traffic passes if the RLS is down. `failure_mode_deny: true` (fail closed) means traffic is blocked if the RLS is down. Use fail open for critical traffic paths where availability > rate limiting guarantee.

---

## 6. External Authorization Filter (ExtAuthz)

ExtAuthz calls an external service for every request and blocks or allows it based on the response. It is used for JWT validation, API key checks, and policy enforcement (e.g., OPA/Open Policy Agent).

```yaml
http_filters:
  - name: envoy.filters.http.ext_authz
    typed_config:
      "@type": type.googleapis.com/envoy.extensions.filters.http.ext_authz.v3.ExtAuthz
      grpc_service:
        envoy_grpc:
          cluster_name: authz_cluster
      failure_mode_allow: false
      with_request_body:
        max_request_bytes: 65536
        allow_partial_message: true
      include_peer_certificate: false
```

The ExtAuthz response can also **add headers** to the forwarded request — this is how JWT claims get passed to upstreams as `x-user-id`, `x-user-role` headers without the upstream needing to validate the token.

---

## 7. Lua Filter

The Lua filter runs a Lua script inline in the request/response path. It is suitable for simple header manipulation, logging, and request transformation where a full WASM filter is overkill.

```yaml
http_filters:
  - name: envoy.filters.http.lua
    typed_config:
      "@type": type.googleapis.com/envoy.extensions.filters.http.lua.v3.LuaPerRoute
      # inline script:
  - name: envoy.filters.http.lua
    typed_config:
      "@type": type.googleapis.com/envoy.extensions.filters.http.lua.v3.Lua
      default_source_code:
        inline_string: |
          function envoy_on_request(request_handle)
            local id = request_handle:headers():get("x-request-id")
            if id == nil or id == "" then
              request_handle:headers():add("x-request-id", request_handle:streamInfo():dynamicMetadata():get("random_value") or "generated-" .. math.random(100000, 999999))
            end
          end

          function envoy_on_response(response_handle)
            response_handle:headers():add("x-processed-by", "envoy-lua")
          end
```

Lua scripts execute in a coroutine per request. `envoy_on_request` runs in the request path; `envoy_on_response` runs in the response path. The Lua VM is per-worker-thread — no shared state across requests (use `request_handle:streamInfo():dynamicMetadata()` for intra-filter communication).

---

## 8. WASM Filter

The WASM filter runs a compiled WebAssembly module that implements the proxy-wasm ABI. WASM offers:
- Language flexibility (Rust, Go, C++, AssemblyScript all have proxy-wasm SDKs)
- Near-native performance
- Stronger isolation than Lua (each request runs in a sandboxed WASM VM)
- Deployability via EnvoyFilter in Istio / Envoy Gateway

```yaml
http_filters:
  - name: envoy.filters.http.wasm
    typed_config:
      "@type": type.googleapis.com/envoy.extensions.filters.http.wasm.v3.Wasm
      config:
        name: "my_filter"
        root_id: "my_filter_root"
        configuration:
          "@type": type.googleapis.com/google.protobuf.StringValue
          value: '{"log_path_prefix": "/api"}'
        vm_config:
          vm_id: "my_filter_vm"
          runtime: "envoy.wasm.runtime.v8"
          code:
            local:
              filename: /etc/envoy/filter.wasm
```

The `vm_config.runtime` options are `envoy.wasm.runtime.v8` (default, full WASM), `envoy.wasm.runtime.wasmtime`, and `envoy.wasm.runtime.null` (native code, for testing). The `local.filename` path must be accessible inside the Envoy container.

---

## 9. Filter Ordering Constraints

The correct order for a production HTTP filter chain:

```
1. WASM filters (run first — can inspect raw headers before any modification)
2. JWT authentication / ExtAuthz (block before spending compute on RLS)
3. Rate limit (block before forwarding to backend)
4. CORS (handle pre-flight before hitting auth — OPTIONS has no token)
5. Lua (lightweight header manipulation)
6. Router (must be last)
```

CORS before auth is a common debate. The argument for CORS before auth: browser pre-flight `OPTIONS` requests don't carry authorization tokens. If auth runs first, pre-flight fails, and the browser never sends the real request. The argument for auth first: a CORS bypass could be used to probe internal APIs. In practice, CORS before auth is correct for public APIs that handle browser traffic.

---

## Debugging

| Symptom | Filter chain diagnostic |
|---------|------------------------|
| 403 on OPTIONS (CORS pre-flight) | CORS filter missing or running after auth filter |
| 429 from Envoy even when RLS is down | `failure_mode_deny: true` — set to false if availability > rate limiting |
| Lua script error silently drops request | Check Envoy logs for `[Lua] script error`; Lua errors default to returning 500 |
| WASM filter not loading | Check `/runtime` admin endpoint; WASM loading errors appear in Envoy's startup logs |
| Header added by route config not visible to upstream | Check if the upstream is HTTP/2 — header names must be lowercase for HTTP/2 |

---

## Checkpoint

**1. In what order do HTTP filters run on the response path?**

Reverse order relative to the request path. If the filter chain is [RateLimit, CORS, Lua, Router], then on response the order is Router → Lua → CORS → RateLimit. The Router processes the upstream response first, then each filter gets to modify the response as it travels back to the downstream.

**2. Why must CORS run before authentication filters in an API serving browser traffic?**

Browser pre-flight `OPTIONS` requests do not carry `Authorization` headers or cookies — the browser sends them before the actual request to check permissions. If the auth filter runs first and rejects `OPTIONS` with a 401, the browser never sends the real request (even if the user is authenticated). CORS must handle `OPTIONS` and return the `Access-Control-*` headers before auth blocks it.

**3. What is the difference between `failure_mode_deny: false` and `failure_mode_deny: true` in the rate limit filter?**

`failure_mode_deny: false` means if the RLS is unreachable or returns an error, the request passes through (fail open — availability wins). `failure_mode_deny: true` means if the RLS is unreachable, the request is blocked with 429 (fail closed — rate limiting guarantee wins). Choose based on whether a brief RLS outage should drop traffic or allow unbounded requests.

**4. How does the Lua filter share state between the request phase and the response phase for the same request?**

Via `request_handle:streamInfo():dynamicMetadata()`. Dynamic metadata is a per-request key-value store that persists across the request/response lifecycle and is accessible to all filters. Set a value in `envoy_on_request`, read it in `envoy_on_response`. Do not use Lua global variables — they are shared across requests in the same thread and create race conditions.

**5. Name the two runtime options for the WASM filter and when to use each.**

`envoy.wasm.runtime.v8` (or `wasmtime`): full sandboxed WASM execution — use in production. `envoy.wasm.runtime.null`: native compiled code without WASM sandbox — use for testing a filter without compiling to WASM, or for maximum performance in a trusted environment. The null runtime requires the native plugin to be linked into the Envoy binary.

➡ Next up: **xDS API** — gRPC transport, ADS, state-of-the-world vs delta, and control-plane design.
