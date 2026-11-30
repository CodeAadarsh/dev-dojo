# Envoy Architecture

Envoy runs in production at Lyft, Google, Microsoft, and Uber handling millions of RPS. It is the data-plane component in Istio, AWS App Mesh, and Consul Connect. The reason it won: a threading model that avoids lock contention, a hot-restart mechanism that eliminates downtime during upgrades, and a programmatic xDS API that lets a control plane push routing updates in milliseconds. This module maps every component from the kernel socket to the upstream endpoint.

---

## 1. The Request Pipeline

A request arriving at an Envoy instance travels a fixed pipeline:

```
kernel socket
      │
      ▼
  Listener (IP:port, protocol detection)
      │
      ▼
  Filter Chain Match (SNI, ALPN, destination IP/port)
      │
      ▼
  Network Filter Chain
      │   ├── TLS Inspector (optional)
      │   ├── HTTP Connection Manager (HCM)  ← most traffic lives here
      │   └── TCP Proxy (non-HTTP pass-through)
      │
      ▼  (inside HCM)
  HTTP Filter Chain
      │   ├── Router
      │   ├── Rate Limit
      │   ├── CORS
      │   ├── WASM / Lua extensions
      │   └── ...
      │
      ▼
  Route Table (virtual hosts → route match → route action)
      │
      ▼
  Cluster (load balancing policy + health check config)
      │
      ▼
  Endpoint (host:port selected by load balancer)
      │
      ▼
  Upstream Connection Pool
      │
      ▼
  Upstream Host
```

Each stage is independently configurable and observable. Listeners own filter chains. Filter chains own the HTTP Connection Manager. The HCM owns the HTTP filter chain and the route configuration. Routes reference clusters. Clusters own endpoints.

---

## 2. Listeners

A **Listener** is a named network location where Envoy accepts connections. At minimum it needs an address (IP + port) and a filter chain.

```yaml
static_resources:
  listeners:
    - name: ingress_http
      address:
        socket_address:
          address: 0.0.0.0
          port_value: 10000
      filter_chains:
        - filters:
            - name: envoy.filters.network.http_connection_manager
              typed_config:
                "@type": type.googleapis.com/envoy.extensions.filters.network.http_connection_manager.v3.HttpConnectionManager
                stat_prefix: ingress_http
                route_config: ...
                http_filters: ...
```

Listeners also support **per-connection buffer limits**, **TCP keepalive**, **UDS (Unix Domain Socket)** addresses, and **QUIC** (via the QUIC listener filter). A single Envoy instance can listen on dozens of ports.

---

## 3. Filter Chain Selection

When a new TCP connection arrives on a listener, Envoy must pick which filter chain to use. The selection logic evaluates these criteria in order:

1. **Destination IP/port** (most specific wins)
2. **Server Name Indication (SNI)** — from TLS ClientHello
3. **ALPN** — application protocol negotiated during TLS
4. **Source IP/port**
5. **Transport protocol** (raw_buffer vs tls)

The first filter chain whose match criteria all pass wins. If no match, the connection is dropped. This is why a single listener can serve both HTTPS (SNI match) and HTTP (no-TLS match) on the same port.

---

## 4. The HTTP Connection Manager

The HTTP Connection Manager (HCM) is Envoy's most important network filter. It:
- Parses HTTP/1.1 and HTTP/2 (and HTTP/3 via QUIC)
- Runs the **HTTP filter chain** (router, auth filters, WASM filters, etc.)
- Performs **route matching** against the route configuration
- Tracks per-request stats automatically

The HCM holds the **route_config** (or a reference to an RDS-managed route config) and the ordered **http_filters** list. The last HTTP filter must always be the router filter — it forwards the request to the selected cluster.

---

## 5. Routes and Virtual Hosts

Inside the HCM, the route configuration organizes routes by **virtual host** (matched on the `Host` / `authority` header):

```yaml
route_config:
  name: local_route
  virtual_hosts:
    - name: api_service
      domains: ["api.example.com", "api.example.com:443"]
      routes:
        - match:
            prefix: "/v2/"
          route:
            cluster: api_v2_cluster
        - match:
            prefix: "/"
          route:
            cluster: api_v1_cluster
            timeout: 30s
```

Route match types: `prefix`, `path` (exact), `safe_regex`. Routes are evaluated top-down; first match wins. A route action can be `route` (forward), `redirect`, or `direct_response` (synthesize a response without touching an upstream).

---

## 6. Clusters

A **Cluster** is Envoy's representation of a logical upstream service. It holds:
- **Type**: STATIC (hardcoded endpoints), STRICT_DNS (re-resolve periodically), LOGICAL_DNS, EDS (dynamic via xDS), or ORIGINAL_DST
- **Load balancing policy**: ROUND_ROBIN, LEAST_REQUEST, RING_HASH, MAGLEV, RANDOM
- **Health checks**: active probing config
- **Circuit breaker thresholds**: max connections, max pending requests, max retries
- **TLS context**: for upstream mTLS

```yaml
clusters:
  - name: api_v2_cluster
    connect_timeout: 1s
    type: STRICT_DNS
    lb_policy: ROUND_ROBIN
    load_assignment:
      cluster_name: api_v2_cluster
      endpoints:
        - lb_endpoints:
            - endpoint:
                address:
                  socket_address:
                    address: api-v2.svc.cluster.local
                    port_value: 8080
```

Clusters with `type: EDS` get their endpoint list from the EDS API — the control plane pushes endpoint updates dynamically without any Envoy restart.

---

## 7. The Connection Pool

Envoy maintains a **connection pool** per (cluster, upstream endpoint, downstream source IP, priority level) tuple. For HTTP/2 upstreams, the pool is a single multiplexed connection with bounded concurrent streams. For HTTP/1.1, the pool is a set of connections with configurable max size.

The connection pool is what makes circuit breaking meaningful: `max_connections` and `max_pending_requests` are enforced at the pool level. When the pool is full, new requests are dropped with a `503` and the `upstream_cx_overflow` or `upstream_rq_pending_overflow` counter increments.

---

## 8. Worker Threads

Envoy uses an **event-driven, non-blocking** architecture with one OS thread per CPU core (configurable via `--concurrency`). There is no shared mutable state between workers — each worker owns its own connection pool, its own stats counters, and its own listener socket (via SO_REUSEPORT).

```
                 ┌────────────────────────────────────┐
Main Thread      │  Init, xDS client, signal handling  │
                 └──────────────┬─────────────────────┘
                                │  config updates dispatched to all workers
                 ┌──────────────▼─────────────────────┐
Worker Thread 0  │  libevent loop, connection pool,     │
                 │  per-thread stats                    │
                 └──────────────────────────────────────┘
Worker Thread 1  │  libevent loop, connection pool, ... │
Worker Thread 2  │  libevent loop, connection pool, ... │
```

Config updates (pushed via xDS) are dispatched to workers via a lock-free message-passing mechanism. Each worker applies the update at its own event loop boundary. During the transition, some workers run the old config and some run the new config — this is safe because Envoy's config objects are immutable; workers hold shared_ptrs to them.

---

## 9. Hot Restart

Envoy supports **hot restart**: launching a new process, draining connections from the old process, and transferring listener sockets — all without dropping a single connection.

The sequence:
1. Launch new Envoy process (new binary, new config) on the same host
2. New process sends `DRAIN_LISTENERS` to old process via Unix domain socket
3. Old process stops accepting new connections on its listeners
4. New process inherits the listener file descriptors from the old process
5. Old process drains existing connections (configurable timeout)
6. Old process exits

The old and new processes share listener file descriptors via `SCM_RIGHTS` over a UDS control channel. This is why there is zero connection drop during an Envoy upgrade in production — the kernel queue accepts new connections, the new process starts serving them, and the old process finishes the in-flight requests.

---

## 10. Admin Interface

Envoy exposes an HTTP admin interface (default port 9901) that is indispensable for debugging:

| Endpoint | Purpose |
|----------|---------|
| `/stats` | All counters, gauges, histograms (Prometheus format at `/stats/prometheus`) |
| `/clusters` | Per-cluster endpoint health, connection pool stats |
| `/listeners` | Current listener config and filter chain summary |
| `/config_dump` | Full current xDS config (listeners, clusters, routes, endpoints) |
| `/runtime` | Dynamic runtime overrides (feature flags) |
| `/ready` | Liveness probe — returns 200 when Envoy is fully initialized |
| `/drain_listeners` | Gracefully drain all listeners (pre-shutdown) |

The `/clusters` endpoint is especially useful: it shows per-endpoint health status, cx overflow counts, and outlier detection ejection state — without attaching a debugger or reading logs.

---

## Debugging

| Symptom | Where to look |
|---------|---------------|
| All requests returning 503 | `/clusters` admin: check `upstream_cx_overflow` or `upstream_rq_pending_overflow` |
| Wrong backend being selected | `/config_dump` → route_config: verify route match order and cluster name |
| TLS handshake failures | `/listeners` → filter_chain: check SNI match and cert config |
| High latency to upstream | `/clusters` → endpoint health check timing; check `upstream_rq_time` histogram |
| Filter not running | `/config_dump` → http_filters: verify filter is in list and correctly ordered |

---

## Checkpoint

**1. Trace a plain HTTP GET request through every Envoy component from kernel socket to upstream TCP connection. Name each stage.**

Socket accept → Listener (matches by address:port) → Filter Chain Selection (no TLS, raw_buffer transport) → Network Filter (HTTP Connection Manager) → HTTP Filter Chain (rate limit, WASM, router) → Route Table (virtual host match, then route match) → Cluster (load balancing selects endpoint) → Connection Pool (HTTP/1.1 or HTTP/2) → Upstream TCP connection.

**2. What is the difference between a Listener filter chain and an HTTP filter chain?**

The Listener filter chain is a list of *network* filters operating on the raw byte stream (or TLS). The HTTP Connection Manager is one entry in the network filter chain. Inside the HCM, the HTTP filter chain operates on decoded HTTP semantics (headers, body, trailers) with full request/response visibility. Network filters are L4; HTTP filters are L7.

**3. How does Envoy distribute config updates to worker threads without taking a lock?**

The main thread receives xDS updates and builds new config objects (immutable). It dispatches pointers to those new objects to each worker via their event loop message queues. Workers atomically swap their shared_ptrs at the event loop boundary. No lock is held during serving. Workers transiently run different configs, which is safe because the objects are immutable.

**4. What happens to in-flight requests during a hot restart?**

The old process receives `DRAIN_LISTENERS`, stops accepting new connections, and continues serving in-flight requests. The new process inherits the listener FDs and starts accepting. In-flight requests on the old process complete normally. After the drain timeout, the old process exits. Zero connections are dropped.

**5. Name three admin endpoints and explain what you'd read from each to debug a production 503 spike.**

`/clusters`: check `upstream_cx_overflow` and `upstream_rq_pending_overflow` to see if circuit breakers are open. `/stats`: filter for `upstream_rq_5xx` to see if upstreams are returning errors. `/config_dump`: verify route_config has not drifted — look for route actions pointing to wrong clusters or missing timeout config.

➡ Next up: **Listeners, Routes & Clusters** — the LDS/RDS/CDS/EDS xDS APIs that make all of this dynamic.
