# Listeners, Routes & Clusters: The xDS API Surface

Envoy's static config (a YAML file baked into a Pod) is a liability in a microservices cluster: every routing change requires a pod restart, every new service needs a manual config update. The xDS API replaces static config with a streaming gRPC protocol where a **control plane** pushes updates to Envoy in milliseconds without restarting. This module covers the four discovery services that compose the xDS API: LDS, RDS, CDS, and EDS.

---

## 1. The xDS Resource Hierarchy

Each xDS API manages one resource type. The types map directly to Envoy's pipeline:

| xDS API | Resource Type | Controls |
|---------|--------------|----------|
| LDS | Listener | Listeners (address, filter chains, HCM config reference) |
| RDS | RouteConfiguration | Virtual hosts and route tables |
| CDS | Cluster | Cluster definitions (LB policy, health checks, circuit breakers) |
| EDS | ClusterLoadAssignment | Endpoint lists per cluster |

The dependency order is strict: a Listener references an RDS route config name. That route config references cluster names. Clusters of type EDS reference EDS cluster names. If EDS is not yet received when a cluster is first pushed, Envoy holds the cluster in a pending state and does not use it.

---

## 2. LDS — Listener Discovery Service

LDS pushes the full set of Listener resources to Envoy. A Listener update replaces the previous listener list atomically — Envoy does not merge individual listeners; the control plane owns the full list.

LDS update flow:
1. Control plane computes the desired listener set (e.g., one per Service in Kubernetes)
2. Control plane sends a `DiscoveryResponse` with type_url `type.googleapis.com/envoy.config.listener.v3.Listener`
3. Envoy applies the new listeners: starts listening on new ports, drains connections on removed ports
4. Envoy sends a `DiscoveryRequest` ACK with the nonce from the response

A Listener that uses RDS for its route config carries only a `rds.route_config_name` reference — it does not embed the routes. This decouples listener topology changes (rare) from route table changes (frequent).

---

## 3. RDS — Route Discovery Service

RDS pushes RouteConfiguration resources. A single Listener can reference an RDS config; the HCM subscribes to that named route config independently of the listener lifecycle.

This decoupling is powerful: you can update routing rules (add a canary route, change weights, add a header match) by pushing only an RDS update — no Listener update needed, no connection drain.

```yaml
# Listener HCM config referencing RDS
route_config_name: ""  # empty = use rds
rds:
  config_source:
    ads: {}
  route_config_name: "api_routes_v1"
```

The RDS resource `api_routes_v1` is then pushed separately via the ADS stream with virtual hosts and routes.

---

## 4. CDS — Cluster Discovery Service

CDS pushes Cluster resources. Like LDS, it delivers the full cluster set atomically. The control plane is responsible for sending all clusters Envoy needs; it cannot send a delta "add this cluster" operation in SotW mode.

A cluster pushed via CDS can reference EDS for its endpoint list (`type: EDS`, `eds_cluster_config.service_name`). Until EDS delivers endpoints for that cluster, the cluster has no healthy endpoints and all requests route to it get 503.

---

## 5. EDS — Endpoint Discovery Service

EDS is the most frequently updated xDS API in a production cluster. Every time a pod scales, restarts, or fails a health check, the control plane pushes an EDS update. The resource type is `ClusterLoadAssignment`:

```yaml
cluster_name: "api_v2_cluster"
endpoints:
  - locality:
      region: us-central1
      zone: us-central1-a
    lb_endpoints:
      - endpoint:
          address:
            socket_address:
              address: 10.0.1.5
              port_value: 8080
        health_status: HEALTHY
      - endpoint:
          address:
            socket_address:
              address: 10.0.1.6
              port_value: 8080
        health_status: HEALTHY
  - locality:
      region: us-central1
      zone: us-central1-b
    lb_endpoints:
      - endpoint:
          address:
            socket_address:
              address: 10.0.2.9
              port_value: 8080
        health_status: DRAINING
```

`health_status: DRAINING` signals that the endpoint is in the process of shutting down — Envoy stops sending new requests but completes in-flight ones. The control plane sets this when a Kubernetes pod receives SIGTERM, allowing graceful drain before the pod is killed.

---

## 6. Virtualhost and Route Matching Deep Dive

Virtual host matching is on the `Host` / `:authority` header. Match types:

| Pattern | Match rule |
|---------|-----------|
| `www.example.com` | Exact match |
| `*.example.com` | Wildcard prefix: matches any subdomain |
| `*` | Catch-all: matches everything |

If multiple virtual hosts match, the most specific one wins (exact > wildcard > catch-all).

Inside a virtual host, routes are evaluated top-down. A route match can combine:
- `prefix` / `path` / `safe_regex` (path matching)
- `headers` (exact, regex, present, range) 
- `query_parameters`

The first route whose **all** conditions match wins.

```yaml
virtual_hosts:
  - name: api
    domains: ["api.example.com"]
    routes:
      - match:
          prefix: "/internal/"
          headers:
            - name: "x-internal-request"
              present_match: true
        route:
          cluster: internal_cluster
      - match:
          prefix: "/internal/"
        direct_response:
          status: 403
          body:
            inline_string: "forbidden"
      - match:
          prefix: "/"
        route:
          cluster: public_cluster
```

This shows the gating pattern: requests to `/internal/` with the magic header go to the internal cluster; all other `/internal/` requests get a synthetic 403 — no upstream involved.

---

## 7. Route Actions

A matched route has three possible actions:

**`route`** — forward to a cluster:
```yaml
route:
  cluster: my_cluster
  timeout: 15s
  retry_policy:
    retry_on: "5xx,connect-failure"
    num_retries: 3
  hash_policy:
    - header:
        header_name: "x-user-id"
```

**`redirect`** — synthesize an HTTP redirect:
```yaml
redirect:
  https_redirect: true
  port_redirect: 443
```

**`direct_response`** — synthesize a response body without touching any upstream:
```yaml
direct_response:
  status: 200
  body:
    inline_string: '{"status":"ok"}'
```

Weighted cluster routing (canary traffic splitting):
```yaml
route:
  weighted_clusters:
    clusters:
      - name: stable_cluster
        weight: 90
      - name: canary_cluster
        weight: 10
```

Envoy distributes requests across clusters proportional to their weights. Weights must sum to 100 (or use `total_weight` to change the denominator).

---

## 8. Filter Chains in Detail

The filter chain on a Listener is a list of network filters that process the raw connection. The most common chains:

**HTTP traffic chain:**
```yaml
filter_chains:
  - filters:
      - name: envoy.filters.network.http_connection_manager
        typed_config: ...
```

**TLS-terminated HTTPS chain:**
```yaml
filter_chains:
  - filter_chain_match:
      transport_protocol: tls
      server_names: ["api.example.com"]
    transport_socket:
      name: envoy.transport_sockets.tls
      typed_config:
        "@type": type.googleapis.com/envoy.extensions.transport_sockets.tls.v3.DownstreamTlsContext
        common_tls_context:
          tls_certificates:
            - certificate_chain:
                filename: /certs/tls.crt
              private_key:
                filename: /certs/tls.key
    filters:
      - name: envoy.filters.network.http_connection_manager
        ...
```

**TCP proxy (non-HTTP) chain:**
```yaml
filter_chains:
  - filters:
      - name: envoy.filters.network.tcp_proxy
        typed_config:
          "@type": type.googleapis.com/envoy.extensions.filters.network.tcp_proxy.v3.TcpProxy
          stat_prefix: db_proxy
          cluster: postgres_cluster
```

---

## 9. Incremental (Delta) xDS

State-of-the-World xDS sends the full resource list on every update. At scale (thousands of clusters, millions of endpoints), a single endpoint change triggers a full EDS snapshot sent to every Envoy instance. Delta xDS solves this:

In delta mode:
- Each `DeltaDiscoveryRequest` carries `resource_names_subscribe` and `resource_names_unsubscribe`
- Each `DeltaDiscoveryResponse` carries only `resources` (added/modified) and `removed_resources` (deleted)
- Envoy tracks local state; the control plane sends only the diff

Delta xDS is strictly more efficient but harder to implement in the control plane. The go-control-plane library supports both.

---

## Debugging

| Problem | xDS diagnostic |
|---------|----------------|
| 503 on a new service | `kubectl exec envoy -- wget -qO- localhost:9901/clusters` → check if the cluster has endpoints |
| Route not matching | `kubectl exec envoy -- wget -qO- localhost:9901/config_dump` → `route_config` section → check virtual host domains and route match order |
| Old config still active after control plane push | Check xDS ACK/NACK in control plane logs; Envoy NACKs on bad config — the previous config remains active |
| Listener not accepting connections | `kubectl exec envoy -- wget -qO- localhost:9901/listeners` → check if listener is listed |

---

## Checkpoint

**1. What does LDS push? What does RDS push? Why is decoupling them useful?**

LDS pushes Listener resources (addresses, filter chains, HCM config references). RDS pushes RouteConfiguration resources (virtual hosts, routes, clusters). Decoupling means routing updates do not require a listener update — no connections are drained when you change route weights or add a header match rule. High-frequency updates (canary weight changes) go through RDS; low-frequency changes (new port) go through LDS.

**2. A cluster has type: EDS. What happens if EDS has not yet delivered endpoints for it when the first request arrives?**

The cluster exists in Envoy's config but has zero healthy endpoints. The first request that routes to it gets a `503` with `no_healthy_upstream`. This is an operational hazard during control-plane startup ordering — CDS should be sent after EDS, or the route should not reference a cluster until its EDS assignment is ready.

**3. Explain weighted cluster routing. What must the weights sum to?**

Weighted cluster routing distributes requests across multiple clusters by weight. By default, weights must sum to 100 (percent model). You can override the denominator with `total_weight`. Envoy tracks the running weight and selects clusters to match the ratios over time — not on every single request (it uses a smooth algorithm, not random per-request).

**4. What is the difference between a `route` action and a `direct_response` action?**

A `route` action forwards the request to an upstream cluster — it requires a healthy endpoint. A `direct_response` synthesizes an HTTP response in Envoy itself without touching any upstream. Use `direct_response` for health check endpoints (return 200 from Envoy itself), synthetic 403s for unauthorized paths, or maintenance pages.

**5. What problem does delta xDS solve? When would you choose SotW over delta?**

Delta xDS reduces bandwidth by sending only changed resources instead of the full set. At scale (10K clusters with frequent pod churn), SotW sends megabytes on each EDS update to every proxy. Delta sends only the changed endpoints. Choose SotW for simpler control-plane implementations or small deployments; choose delta when the EDS fan-out is a bottleneck.

➡ Next up: **HTTP Filter Chain** — the ordered list of L7 filters between the HCM and the router.
