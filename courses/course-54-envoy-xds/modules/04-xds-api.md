# xDS API: gRPC Transport, ADS, and Control Plane Design

The xDS API is the protocol that separates Envoy from its configuration source. Without xDS, Envoy is just a proxy that reads a YAML file. With xDS, Envoy becomes a programmable data plane that a control plane drives in real time. This module covers the gRPC wire protocol, the aggregated discovery service (ADS) pattern, state-of-the-world vs delta modes, and what a production control plane must implement.

---

## 1. The xDS Wire Protocol

Each xDS API is a bidirectional gRPC stream. The control plane acts as a gRPC server; Envoy connects as a client. The fundamental message exchange is:

```
Envoy (client)                         Control Plane (server)
      │                                        │
      │── DiscoveryRequest ──────────────────► │
      │   type_url: ".../Listener"             │
      │   version_info: ""                     │
      │   resource_names: []                   │
      │                                        │
      │◄── DiscoveryResponse ─────────────────│
      │   type_url: ".../Listener"             │
      │   version_info: "1"                    │
      │   nonce: "abc123"                      │
      │   resources: [Listener{...}, ...]      │
      │                                        │
      │── DiscoveryRequest (ACK) ─────────────►│
      │   version_info: "1"                    │
      │   nonce: "abc123"                      │
      │   resource_names: []                   │
      │                                        │
```

**Key protocol rules:**
- Envoy sends a `DiscoveryRequest` to subscribe to a resource type (or specific named resources)
- The control plane sends a `DiscoveryResponse` with the current resource set
- Envoy ACKs by echoing `version_info` and `nonce` back; NACKs by sending `error_detail` with the nonce
- The control plane must not send another response until it has received the ACK/NACK for the previous one (flow control)
- If Envoy NACKs, the control plane should send the last good version — Envoy keeps the previously accepted config

---

## 2. The NACK Lifecycle

NACK (negative acknowledgement) is the mechanism that prevents Envoy from applying bad config. When Envoy receives a `DiscoveryResponse` and the new config fails validation:

```
Envoy                                   Control Plane
  │◄── DiscoveryResponse (version "2") ──────│
  │    (bad cluster: missing connect_timeout) │
  │                                           │
  │── DiscoveryRequest (NACK) ───────────────►│
  │   version_info: "1"  ← previous good version
  │   nonce: "xyz"       ← matches the bad response
  │   error_detail:                           │
  │     message: "invalid connect_timeout"    │
  │                                           │
  ▼ (Envoy continues using version "1" config) │
```

After a NACK, the control plane should fix the config and push a new `DiscoveryResponse` with version "3" (not re-send version "2"). Envoy will only accept and apply the response if it passes validation.

---

## 3. ADS — Aggregated Discovery Service

Without ADS, Envoy opens a separate gRPC stream for each xDS API (LDS, RDS, CDS, EDS). The problem: ordering guarantees across streams are impossible. A CDS update referencing a new cluster can arrive before the EDS update that provides its endpoints — resulting in a brief 503 window.

ADS multiplexes all xDS APIs over a **single** bidirectional gRPC stream using `type_url` to distinguish resource types:

```protobuf
service AggregatedDiscoveryService {
  rpc StreamAggregatedResources(stream DiscoveryRequest)
      returns (stream DiscoveryResponse);
  rpc DeltaAggregatedResources(stream DeltaDiscoveryRequest)
      returns (stream DeltaDiscoveryResponse);
}
```

The control plane controls update ordering over the ADS stream:
1. Send EDS (endpoints for a new cluster) first
2. Send CDS (the new cluster definition referencing those EDS endpoints) second
3. Send RDS (a new route pointing to the new cluster) third
4. Send LDS (a listener referencing the new route) last

This ordering ensures Envoy always has the downstream resources before the resources that depend on them. The 503 window on new service deployment collapses to near zero.

---

## 4. State-of-the-World (SotW) vs Delta xDS

**State-of-the-World (SotW):**
- Each `DiscoveryResponse` contains the **complete, current list** of resources for that type
- Envoy replaces its previous understanding with the new list
- Control plane must track the full set and send it on every change
- Simple to implement; O(N) bandwidth per update where N is total resources

**Delta xDS:**
- Each `DeltaDiscoveryResponse` contains only **added/modified** resources and **removed** resource names
- Envoy applies the delta to its local state
- Control plane must track per-client state (which resources each Envoy has)
- Complex to implement; O(change_size) bandwidth per update

```
SotW at scale:
  1000 services, each with 10 endpoints = 10,000 endpoints
  One pod restart → one endpoint change → full 10,000-endpoint snapshot sent to every proxy
  At 1000 Envoy instances: 10,000 × 1000 = 10M endpoint records sent per pod restart

Delta at scale:
  One pod restart → one DeltaDiscoveryResponse with 1 endpoint change × 1000 Envoy instances
```

The go-control-plane library implements both. Use SotW for < 1000 services. Use delta when EDS fan-out becomes a bandwidth or CPU bottleneck.

---

## 5. The go-control-plane Control Plane

The reference implementation of an xDS control plane in Go is `github.com/envoyproxy/go-control-plane`. It provides:

- `cache.SnapshotCache`: stores the current xDS snapshot (all resources for all Envoy node IDs)
- `server.NewServer`: creates a gRPC server that serves the ADS and individual xDS streams
- `resource.NewSnapshot`: creates a versioned snapshot with all resource types

The key abstraction is the **snapshot**: a versioned, consistent view of all xDS resources for a given Envoy node. When you update the snapshot, go-control-plane notifies all connected Envoy instances subscribed to that node ID.

```go
// Minimal go-control-plane control plane
cache := gocache.NewSnapshotCache(true, gocache.IDHash{}, logger)
srv := server.NewServer(ctx, cache, nil)
grpcServer := grpc.NewServer()
discoverygrpc.RegisterAggregatedDiscoveryServiceServer(grpcServer, srv)

// Push a new snapshot
snap, _ := gocache.NewSnapshot("v1",
    map[resource.Type][]types.Resource{
        resource.ClusterType:  {cluster1},
        resource.EndpointType: {endpoint1},
        resource.ListenerType: {listener1},
        resource.RouteType:    {route1},
    },
)
cache.SetSnapshot(ctx, "envoy-node-id", snap)
```

---

## 6. Node Identity

Envoy identifies itself to the control plane via the `node` field in every `DiscoveryRequest`:

```yaml
# envoy.yaml bootstrap config
node:
  id: "envoy-node-1"
  cluster: "my-service"
  metadata:
    region: "us-central1"
    zone: "us-central1-a"
    app: "api"
```

The control plane uses the `node.id` (or `node.cluster`, or metadata fields) to decide which xDS snapshot to serve. This is how a control plane implements per-service configuration: different node IDs get different route configs, different cluster lists, different rate limits.

---

## 7. Control Plane Design Patterns

**Kubernetes-native control plane:** Watch Kubernetes resources (Services, Ingresses, Custom Resources) and translate them to xDS resources. This is what Istio's Pilot/Istiod, Contour, and Envoy Gateway do.

```
Kubernetes API server
    │
    ▼  (informer watches)
Control Plane (Go process)
    │  translates K8s resources → xDS
    ▼
go-control-plane snapshot cache
    │
    ▼  (ADS stream)
Envoy proxies
```

**Ordering rule for new service deployment:**
1. EDS snapshot with new endpoints
2. CDS snapshot with new cluster
3. RDS snapshot with new route
4. LDS snapshot with updated listener (if needed)

Each step must wait for Envoy to ACK before the next step — otherwise you create a window where Envoy has a cluster without endpoints (503) or a route pointing to a nonexistent cluster (503). ADS does not automatically enforce this; the control plane must sequence the snapshot updates.

---

## 8. Debugging xDS

The `/config_dump` admin endpoint shows Envoy's current applied xDS config and each resource's `version_info`:

```bash
kubectl exec -n dojo-envoy envoy-pod -- wget -qO- localhost:9901/config_dump | \
  python3 -c "import sys,json; d=json.load(sys.stdin); [print(c['name'], c.get('version_info','?')) for c in d.get('configs',[]) if 'version_info' in c]"
```

The `/stats` endpoint exposes xDS-related counters:
- `control_plane.connected_state`: 1 if connected, 0 if disconnected
- `control_plane.pending_requests`: outstanding `DiscoveryResponse` messages not yet ACKed
- `cluster_manager.cds.update_success`: CDS updates successfully applied
- `cluster_manager.cds.update_rejected`: CDS updates that Envoy NACKed

---

## Checkpoint

**1. What is the difference between a DiscoveryRequest ACK and a NACK? What does Envoy do with its config after a NACK?**

An ACK echoes the response's `version_info` and `nonce` with no `error_detail`. A NACK echoes the `nonce` but sets `version_info` to the previous good version and includes an `error_detail` message. After a NACK, Envoy continues using the last successfully applied config — the bad config is never activated.

**2. Why does ADS solve a problem that separate per-API streams cannot?**

Separate streams have no ordering guarantees across each other. A CDS update (new cluster) can arrive at Envoy before the EDS update (endpoints for that cluster) because they travel on independent TCP connections with independent buffering. ADS multiplexes all types over one stream, so the control plane controls update ordering — it sends EDS before CDS, CDS before RDS, ensuring dependent resources always exist before the resources that reference them.

**3. What is a snapshot in go-control-plane? What field determines which snapshot an Envoy instance receives?**

A snapshot is a versioned, immutable set of all xDS resources (listeners, clusters, routes, endpoints) for a specific Envoy node. The `node.id` in Envoy's bootstrap config is the key used by `SnapshotCache` to look up which snapshot to serve. Different node IDs can have completely different snapshots — this is how a control plane provides per-service or per-tenant configuration.

**4. Describe the correct snapshot update sequence for deploying a new backend service with zero 503s.**

1. Create EDS snapshot: add endpoints for the new service. 2. Create CDS snapshot: add the cluster definition referencing those EDS endpoints. 3. Create RDS snapshot: add a route pointing to the new cluster. 4. Create LDS snapshot: update the listener if a new port is needed. Wait for Envoy ACK between each step. This order guarantees endpoints exist before the cluster, cluster exists before the route, and route exists before the listener.

**5. When would you choose delta xDS over SotW? What must the control plane track that SotW does not require?**

Choose delta when total resource count is large (thousands of clusters, millions of endpoints) and change frequency is high — SotW's O(total_resources) per-update cost becomes prohibitive. Delta requires the control plane to track per-client state: which resources each Envoy has acknowledged, so it can send only the diff. SotW is stateless per-client — the control plane maintains only the current snapshot, not each client's state.

➡ Next up: **Circuit Breaking & Outlier Detection** — thresholds, panic mode, and automatic endpoint ejection.
