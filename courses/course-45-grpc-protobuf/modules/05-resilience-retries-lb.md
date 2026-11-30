# Resilience, Retries, and Load Balancing in gRPC

> At Uber, every trip request flows through hundreds of gRPC hops. A single unretried transient failure multiplied by the fan-out of a large microservices graph would cause cascading 5xx spikes. The retry policy, hedging, and client-side load balancing baked into gRPC's service config are what make that graph resilient without burdening every application team with custom retry logic.

gRPC's resilience primitives live at the channel level, not in application code. You configure a service config (a JSON document) that the resolver returns alongside addresses, and the channel interprets it. This separation means you can change retry behavior via your service registry without deploying new code.

---

## 1. The gRPC Service Config

The service config is a JSON document attached to a name resolution result. In production it comes from DNS TXT records or a service mesh control plane. In tests you inject it directly:

```go
import (
    "google.golang.org/grpc"
    "google.golang.org/grpc/credentials/insecure"
)

const serviceConfig = `{
  "methodConfig": [{
    "name": [{"service": "echo.v1.EchoService"}],
    "retryPolicy": {
      "maxAttempts": 4,
      "initialBackoff": "0.1s",
      "maxBackoff": "1s",
      "backoffMultiplier": 2.0,
      "retryableStatusCodes": ["UNAVAILABLE", "RESOURCE_EXHAUSTED"]
    },
    "timeout": "5s",
    "waitForReady": true
  }]
}`

func dial(target string) (*grpc.ClientConn, error) {
    return grpc.NewClient(target,
        grpc.WithTransportCredentials(insecure.NewCredentials()),
        grpc.WithDefaultServiceConfig(serviceConfig),
    )
}
```

Key fields:
- `maxAttempts` — total attempts including the first (not retries). Max allowed by gRPC is 5.
- `initialBackoff` / `maxBackoff` / `backoffMultiplier` — exponential backoff parameters.
- `retryableStatusCodes` — only `UNAVAILABLE` and `RESOURCE_EXHAUSTED` are safe to retry by default; `INTERNAL` is not (non-idempotent operations may have side effects).
- `waitForReady` — the channel blocks until a subchannel is ready rather than fast-failing. Useful for startup races.

---

## 2. Retry Policy Deep Dive

gRPC retries are transparent to the application code. The channel intercepts a failing response and re-issues the RPC on the same or a different subchannel, up to `maxAttempts - 1` additional times.

```
Attempt 1 → UNAVAILABLE (subchannel 192.168.1.10:9090 died)
  wait 100ms
Attempt 2 → UNAVAILABLE (picked same address from round-robin)
  wait 200ms
Attempt 3 → OK
```

Retry eligibility rules:
1. The status code must be in `retryableStatusCodes`.
2. The request must be replayable — buffered in memory. gRPC limits the buffer to `MaxCallAttemptBufferSize` (default 256 KB). Streaming RPCs with large sends are NOT retried once the first send is acknowledged.
3. The per-call deadline (from the service config `timeout` or from `context.WithDeadline`) must not have expired.

```go
// Per-call override via CallOption — overrides service config timeout for this call
ctx, cancel := context.WithTimeout(ctx, 3*time.Second)
defer cancel()

resp, err := client.Echo(ctx, &pb.EchoRequest{Message: "hello"},
    grpc.WaitForReady(true),
)
```

---

## 3. Hedging

Hedging is an aggressive form of speculation: after `hedgingDelay`, a second in-flight request is sent to a different backend while the first is still pending. The first successful response wins; the others are cancelled.

```json
{
  "methodConfig": [{
    "name": [{"service": "echo.v1.EchoService", "method": "Echo"}],
    "hedgingPolicy": {
      "maxAttempts": 3,
      "hedgingDelay": "50ms",
      "nonFatalStatusCodes": ["UNAVAILABLE"]
    }
  }]
}
```

Hedge vs retry tradeoff:

| Property | Retry | Hedging |
|---|---|---|
| When extra request fires | After failure | After delay (concurrent) |
| Tail latency improvement | No | Yes (cuts p99) |
| Load amplification | Bounded by failure rate | Always `maxAttempts` × throughput |
| Idempotency required | Yes | Strictly yes |

Hedging at 50 ms delay with `maxAttempts=3` means three in-flight RPCs for any call that takes longer than 100 ms. Use it only for read-only methods where triple server load is acceptable.

---

## 4. Client-Side Load Balancing

gRPC implements LB entirely in the client. The channel holds a set of subchannels — one per resolved address — and the LB policy picks which subchannel to use for each RPC.

```
                 ┌─────────────────────────────────┐
   Client        │  gRPC Channel                   │
   application ──┼──> LB Policy ──> Subchannel[0] ─┼──> server-a:9090
                 │             ──> Subchannel[1] ─┼──> server-b:9090
                 │             ──> Subchannel[2] ─┼──> server-c:9090
                 └─────────────────────────────────┘
   Name resolver returns [a, b, c] addresses + service config
```

Built-in policies:

| Policy | Selection | Use when |
|---|---|---|
| `pick_first` (default) | First ready subchannel | Sticky sessions, sidecars |
| `round_robin` | Rotate across all ready | Stateless services, most microservices |
| `grpclb` | Delegate to external LB server | Legacy Google-style LB (deprecated) |
| `rls` (Routing Lookup Service) | Per-RPC header-based routing | Advanced A/B, canary |

```go
// Enable round-robin via service config
const lbConfig = `{"loadBalancingConfig": [{"round_robin": {}}]}`

conn, _ := grpc.NewClient("dns:///myservice.example.com:9090",
    grpc.WithTransportCredentials(insecure.NewCredentials()),
    grpc.WithDefaultServiceConfig(lbConfig),
)
```

The `dns:///` scheme triggers the DNS resolver which returns all A records. Without the triple-slash, gRPC uses pass-through (single address). **This is a common pitfall**: pointing gRPC at a Kubernetes Service ClusterIP without `dns:///` means all load goes to one pod because the channel only connects to the VIP, not the pod IPs.

---

## 5. Name Resolution

```
Target string format:
  scheme://authority/endpoint

Examples:
  dns:///myservice.namespace.svc.cluster.local:9090   (DNS resolver)
  xds:///myservice.example.com                        (xDS / Envoy)
  passthrough:///192.0.2.1:9090                       (single address)
```

For Kubernetes with client-side LB, use the headless service (ClusterIP: None):

```yaml
# headless-svc.yaml — returns pod IPs directly from DNS
apiVersion: v1
kind: Service
metadata:
  name: echo-headless
spec:
  clusterIP: None
  selector:
    app: echo
  ports:
  - port: 9090
    targetPort: 9090
```

```go
conn, _ := grpc.NewClient(
    "dns:///echo-headless.default.svc.cluster.local:9090",
    grpc.WithDefaultServiceConfig(`{"loadBalancingConfig":[{"round_robin":{}}]}`),
    grpc.WithTransportCredentials(insecure.NewCredentials()),
)
```

With a standard ClusterIP service, kube-proxy handles LB at L4 (iptables DNAT) and gRPC never sees multiple addresses. With a headless service + `dns:///`, gRPC gets all pod IPs, creates one subchannel per pod, and applies round-robin at L7.

---

## 6. Keepalives and Connection Management

Long-lived gRPC connections can be severed by firewalls, NAT tables, or load balancers that time out idle TCP connections. gRPC's keepalive pings detect dead connections before an RPC fails.

```go
import "google.golang.org/grpc/keepalive"

// Client keepalive
conn, _ := grpc.NewClient(target,
    grpc.WithTransportCredentials(insecure.NewCredentials()),
    grpc.WithKeepaliveParams(keepalive.ClientParameters{
        Time:                10 * time.Second, // send ping after 10s idle
        Timeout:             5 * time.Second,  // wait 5s for pong
        PermitWithoutStream: true,             // ping even with no active RPCs
    }),
)

// Server keepalive enforcement
srv := grpc.NewServer(
    grpc.KeepaliveParams(keepalive.ServerParameters{
        MaxConnectionIdle: 15 * time.Second, // close idle connections
        MaxConnectionAge:  2 * time.Minute,  // rolling restart friendliness
        Time:              5 * time.Second,
        Timeout:           1 * time.Second,
    }),
    grpc.KeepaliveEnforcementPolicy(keepalive.EnforcementPolicy{
        MinTime:             5 * time.Second, // reject too-frequent pings
        PermitWithoutStream: true,
    }),
)
```

`MaxConnectionAge` is critical for Kubernetes rolling updates: pods restart, and gRPC clients holding long-lived connections won't pick up new pods unless old connections are periodically cycled. Setting `MaxConnectionAge: 2m` with `MaxConnectionAgeGrace: 10s` causes the server to send a GOAWAY frame after 2 minutes, cleanly draining the connection and forcing the client to reconnect (and re-resolve DNS, picking up new pod addresses).

---

## 7. Deadline Budgets Across Hops

Each service in a call chain must pass the deadline down, not reset it. The pattern is to propagate the incoming context, optionally trimming a small buffer for local processing:

```go
func (s *OrderService) PlaceOrder(ctx context.Context, req *pb.OrderRequest) (*pb.OrderResponse, error) {
    // Check if deadline is already expired before doing any work
    if deadline, ok := ctx.Deadline(); ok {
        if time.Until(deadline) < 50*time.Millisecond {
            return nil, status.Error(codes.DeadlineExceeded, "insufficient deadline budget")
        }
    }

    // Pass context directly — the original deadline propagates through gRPC metadata
    inventory, err := s.inventoryClient.Reserve(ctx, &invpb.ReserveRequest{
        ItemId:   req.ItemId,
        Quantity: req.Quantity,
    })
    if err != nil {
        return nil, fmt.Errorf("inventory reserve: %w", err)
    }

    payment, err := s.paymentClient.Charge(ctx, &paypb.ChargeRequest{
        UserId: req.UserId,
        Amount: req.Amount,
    })
    if err != nil {
        // If inventory was reserved, compensate
        _, _ = s.inventoryClient.Release(ctx, &invpb.ReleaseRequest{ItemId: req.ItemId})
        return nil, fmt.Errorf("payment charge: %w", err)
    }

    return &pb.OrderResponse{OrderId: payment.TransactionId}, nil
}
```

```
ASCII: Deadline propagation across A → B → C

Client sets deadline T=1000ms
   │
   ▼
 Service A (arrived at T=10ms remaining: 990ms)
   │  calls B with same context (remaining: ~985ms)
   ▼
 Service B (arrived at T=20ms remaining: 965ms)
   │  calls C with same context (remaining: ~960ms)
   ▼
 Service C (slow: 970ms) → DEADLINE_EXCEEDED at T=1000ms
   │
   ◄─ DEADLINE_EXCEEDED propagates back up the chain
   │
 Service B receives DEADLINE_EXCEEDED, returns to A
   │
 Service A receives DEADLINE_EXCEEDED, returns to Client
   │
 Client sees codes.DeadlineExceeded in the error
```

If service A created a new timeout (`context.WithTimeout(context.Background(), 2*time.Second)`) instead of propagating, C could take 2 seconds even though the user's browser has long since timed out at 1 second. This wastes resources and prevents the client from getting a fast failure signal.

---

## 8. The Wait-for-Ready Semantic

By default, if no subchannel is ready when an RPC is dispatched, gRPC fails immediately with `UNAVAILABLE`. This is "fail-fast" behavior and is good for detecting misconfigured targets quickly.

For services that start up slowly (waiting for a sidecar, warming caches), `WaitForReady(true)` causes the RPC to block until a subchannel becomes available or the deadline expires:

```go
resp, err := client.Echo(ctx, req, grpc.WaitForReady(true))
```

Combined with a service config `waitForReady: true`, this handles Kubernetes pod restarts gracefully: in-flight RPCs wait rather than failing with UNAVAILABLE during the brief window when old pods are terminating and new ones are not yet ready.

---

## Debugging

**Check active connections and subchannel state via channelz:**
```bash
# If the server has reflection enabled:
grpcurl -plaintext localhost:9090 grpc.channelz.v1.Channelz/GetTopChannels
```

**Inspect retry behavior with verbose logging:**
```bash
GRPC_GO_LOG_VERBOSITY_LEVEL=99 GRPC_GO_LOG_SEVERITY_LEVEL=info go run ./cmd/client
```

**Simulate UNAVAILABLE to test retry policy:**
```go
// In a test, return UNAVAILABLE for first N calls
var callCount int32
srv := &echoServer{
    echoFn: func(ctx context.Context, req *pb.EchoRequest) (*pb.EchoResponse, error) {
        n := atomic.AddInt32(&callCount, 1)
        if n <= 2 {
            return nil, status.Error(codes.Unavailable, "simulated unavailable")
        }
        return &pb.EchoResponse{Message: req.Message}, nil
    },
}
```

**Check if service config is being applied:**
```go
// Enable env var tracing
// GRPC_GO_LOG_VERBOSITY_LEVEL=2 shows service config parsing
```

---

## Checkpoint

**Q1: Why is `maxAttempts` capped at 5 in the gRPC retry spec?**
A: To prevent retry storms. With a fan-out of 100 and maxAttempts=10, a single transient failure at a leaf can cause 1000 RPCs. The cap forces teams to design for resilience elsewhere (circuit breakers, bulkheads).

**Q2: What's the difference between retry and hedging?**
A: Retry fires *after* a failure response. Hedging fires *after a time delay* while the original is still pending. Hedging reduces tail latency at the cost of always sending extra requests (not just on failure). Retry is cheaper but doesn't help with slow-not-failed backends.

**Q3: Why does pointing gRPC at a ClusterIP Service break client-side LB?**
A: The ClusterIP is a single VIP. The DNS resolver returns one address. The channel creates one subchannel. All RPCs go to that one subchannel, and kube-proxy distributes them (L4). To get gRPC to L7 round-robin, you need the headless service + `dns:///` so the resolver returns all pod IPs.

**Q4: What is `MaxConnectionAge` for?**
A: It causes the server to periodically GOAWAY connections, forcing clients to reconnect. This is critical for rolling updates — without it, existing clients never re-resolve DNS to discover new pods, and old pods take traffic until manually forced closed.

**Q5: How does cancellation differ from deadline expiry at the wire level?**
A: Both result in `RST_STREAM` on the HTTP/2 layer, closing the stream. The gRPC status code differs: cancellation → `CANCELLED`; deadline → `DEADLINE_EXCEEDED`. Downstream services distinguish them via the gRPC-status trailer.
