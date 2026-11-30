# gRPC in Production

> Netflix routes ~10 billion API calls per day. Dropbox migrated hundreds of internal services from HTTP/JSON to gRPC and reported 2–10x bandwidth reduction. Slack uses gRPC for its mobile API. What unites these deployments is not just the choice of protocol — it's the operational layer: health checking, reflection, observability, load testing, and routing through service meshes. This module covers what a gRPC service looks like in a production cluster.

Production gRPC is a different problem from writing the first working service. The working service is 50 lines. The production-ready service has health checks, structured logging, distributed traces, graceful shutdown, and survives a rolling Envoy upgrade. This module connects the dots.

---

## 1. The gRPC Health Checking Protocol

The [gRPC Health Checking Protocol](https://github.com/grpc/grpc/blob/master/doc/health-checking.md) defines a standard service (`grpc.health.v1.Health`) that Kubernetes probes, load balancers, and service mesh control planes know how to call.

```proto
// health/v1/health.proto (from grpc.health.v1 — already in grpc/health package)
service Health {
  rpc Check(HealthCheckRequest) returns (HealthCheckResponse);
  rpc Watch(HealthCheckRequest) returns (stream HealthCheckResponse);
}

message HealthCheckRequest {
  string service = 1; // empty string = overall server health
}

message HealthCheckResponse {
  enum ServingStatus {
    UNKNOWN = 0;
    SERVING = 1;
    NOT_SERVING = 2;
    SERVICE_UNKNOWN = 3; // for per-service checks only
  }
  ServingStatus status = 1;
}
```

Wire it into your server:

```go
import (
    "google.golang.org/grpc"
    "google.golang.org/grpc/health"
    healthpb "google.golang.org/grpc/health/grpc_health_v1"
)

func main() {
    srv := grpc.NewServer()

    // Register your application service
    pb.RegisterBookServiceServer(srv, &bookServer{})

    // Register health service
    healthSrv := health.NewServer()
    healthpb.RegisterHealthServer(srv, healthSrv)

    // Mark each service SERVING after initialization
    healthSrv.SetServingStatus("mycompany.books.v1.BookService", healthpb.HealthCheckResponse_SERVING)
    healthSrv.SetServingStatus("", healthpb.HealthCheckResponse_SERVING) // overall

    // During shutdown: mark NOT_SERVING before stopping
    // This lets the load balancer drain traffic before the port closes
    defer func() {
        healthSrv.SetServingStatus("", healthpb.HealthCheckResponse_NOT_SERVING)
        srv.GracefulStop()
    }()

    lis, _ := net.Listen("tcp", ":9090")
    srv.Serve(lis)
}
```

**Kubernetes probe configuration:**
```yaml
livenessProbe:
  grpc:
    port: 9090
    service: ""       # empty = overall server health
  initialDelaySeconds: 5
  periodSeconds: 10

readinessProbe:
  grpc:
    port: 9090
    service: "mycompany.books.v1.BookService"
  initialDelaySeconds: 2
  periodSeconds: 5
```

The `grpc` probe type requires Kubernetes 1.24+ and kubelet's `grpc` probe support. For older clusters, use `exec: ["grpc_health_probe", "-addr=:9090"]` with the [grpc-health-probe](https://github.com/grpc-ecosystem/grpc-health-probe) binary in your container image.

---

## 2. Server Reflection

gRPC reflection allows clients to query a server for its service definitions without having the .proto files. This powers `grpcurl` and GUI tools like Kreya, Postman, and Bloomrpc.

```go
import "google.golang.org/grpc/reflection"

func main() {
    srv := grpc.NewServer()
    pb.RegisterBookServiceServer(srv, &bookServer{})

    // Enable reflection — disable in production if service definitions are confidential
    reflection.Register(srv)

    lis, _ := net.Listen("tcp", ":9090")
    srv.Serve(lis)
}
```

With reflection enabled:
```bash
# List all services
grpcurl -plaintext localhost:9090 list

# Describe a service
grpcurl -plaintext localhost:9090 describe mycompany.books.v1.BookService

# Describe a message
grpcurl -plaintext localhost:9090 describe mycompany.books.v1.Book

# Call a method with JSON input
grpcurl -plaintext -d '{"name": "publishers/acme/books/book-1"}' \
  localhost:9090 mycompany.books.v1.BookService/GetBook
```

---

## 3. gRPC-Gateway: REST Transcoding

[grpc-gateway](https://github.com/grpc-ecosystem/grpc-gateway) generates a reverse-proxy HTTP/JSON → gRPC translation layer from proto annotations. This lets you expose a REST API backed by your gRPC service with zero application logic duplication.

```proto
syntax = "proto3";
package books.v1;

import "google/api/annotations.proto";

option go_package = "example.com/books/v1;booksv1";

service BookService {
  rpc GetBook(GetBookRequest) returns (Book) {
    option (google.api.http) = {
      get: "/v1/{name=publishers/*/books/*}"
    };
  }
  rpc CreateBook(CreateBookRequest) returns (Book) {
    option (google.api.http) = {
      post: "/v1/{parent=publishers/*}/books"
      body: "book"
    };
  }
  rpc ListBooks(ListBooksRequest) returns (ListBooksResponse) {
    option (google.api.http) = {
      get: "/v1/{parent=publishers/*}/books"
    };
  }
}
```

The generated gateway is a standard `http.Handler`:

```go
import (
    "context"
    "net/http"

    "github.com/grpc-ecosystem/grpc-gateway/v2/runtime"
    "google.golang.org/grpc"
    "google.golang.org/grpc/credentials/insecure"
    booksv1 "example.com/books/v1"
)

func runGateway(ctx context.Context, grpcAddr string) error {
    mux := runtime.NewServeMux()
    opts := []grpc.DialOption{grpc.WithTransportCredentials(insecure.NewCredentials())}

    if err := booksv1.RegisterBookServiceHandlerFromEndpoint(ctx, mux, grpcAddr, opts); err != nil {
        return err
    }

    return http.ListenAndServe(":8080", mux)
}
```

After this, `GET /v1/publishers/acme/books/book-1` translates to a gRPC call to `BookService.GetBook` with `name="publishers/acme/books/book-1"`.

**When to use grpc-gateway:**
- External clients that only speak REST (browsers, mobile apps, third-party integrations)
- Gradual migration from HTTP/JSON to gRPC
- Regulatory requirements for REST documentation (OpenAPI spec generation is also built in)

---

## 4. Observability: OpenTelemetry Interceptors

```go
import (
    "go.opentelemetry.io/contrib/instrumentation/google.golang.org/grpc/otelgrpc"
    "google.golang.org/grpc"
)

// Server: add OTel interceptors for tracing + metrics
srv := grpc.NewServer(
    grpc.StatsHandler(otelgrpc.NewServerHandler()),
)

// Client: propagate trace context in outgoing calls
conn, _ := grpc.NewClient(target,
    grpc.WithTransportCredentials(insecure.NewCredentials()),
    grpc.WithStatsHandler(otelgrpc.NewClientHandler()),
)
```

`otelgrpc.NewServerHandler()` automatically:
- Creates a span for each incoming RPC with the method name as the span name
- Extracts W3C TraceContext (or B3) from gRPC metadata headers
- Records RPC duration, error code, and status as span attributes
- Integrates with any OTel-compatible backend (Jaeger, Zipkin, Tempo, Honeycomb)

Custom span attributes:

```go
import (
    "go.opentelemetry.io/otel"
    "go.opentelemetry.io/otel/attribute"
    "go.opentelemetry.io/otel/trace"
)

func (s *BookService) GetBook(ctx context.Context, req *pb.GetBookRequest) (*pb.Book, error) {
    span := trace.SpanFromContext(ctx)
    span.SetAttributes(
        attribute.String("book.name", req.Name),
        attribute.String("db.system", "postgresql"),
    )

    book, err := s.db.GetBook(ctx, req.Name)
    if err != nil {
        span.RecordError(err)
        return nil, status.Errorf(codes.Internal, "db: %v", err)
    }

    span.SetAttributes(attribute.String("book.title", book.Title))
    return book, nil
}
```

**Structured logging with method and trace context:**

```go
func loggingInterceptor(logger *slog.Logger) grpc.UnaryServerInterceptor {
    return func(ctx context.Context, req any, info *grpc.UnaryServerInfo, handler grpc.UnaryHandler) (any, error) {
        start := time.Now()
        span := trace.SpanFromContext(ctx)
        sc := span.SpanContext()

        resp, err := handler(ctx, req)
        dur := time.Since(start)
        code := status.Code(err)

        logger.InfoContext(ctx, "grpc",
            "method", info.FullMethod,
            "duration_ms", dur.Milliseconds(),
            "code", code.String(),
            "trace_id", sc.TraceID().String(),
            "span_id", sc.SpanID().String(),
            "error", err,
        )
        return resp, err
    }
}
```

---

## 5. Channelz: Internal Diagnostics

Channelz is gRPC's built-in introspection service that exposes connection state, subchannel health, and RPC statistics via a gRPC service.

```go
import "google.golang.org/grpc/channelz/service"

func main() {
    srv := grpc.NewServer()
    service.RegisterChannelzServiceToServer(srv) // registers grpc.channelz.v1.Channelz
    // ... rest of setup
}
```

Query it:
```bash
# List top-level channels
grpcurl -plaintext localhost:9090 grpc.channelz.v1.Channelz/GetTopChannels '{}'

# Get server sockets
grpcurl -plaintext localhost:9090 grpc.channelz.v1.Channelz/GetServers '{}'
```

Channelz data is invaluable for diagnosing:
- Subchannel flaps (repeated TRANSIENT_FAILURE)
- Connection count vs concurrency imbalance
- Flow control backpressure on specific subchannels
- Pick counts (how many RPCs went to each backend)

---

## 6. Load Testing with ghz

[ghz](https://ghz.sh) is a gRPC load testing tool. It uses reflection or a local proto to send RPCs at a specified rate.

```bash
# Install
go install github.com/bojand/ghz/cmd/ghz@latest

# Basic unary load test
ghz --insecure \
    --proto ./proto/books/v1/books.proto \
    --call books.v1.BookService.GetBook \
    --data '{"name": "publishers/acme/books/book-1"}' \
    --rps 100 \
    --duration 30s \
    localhost:9090

# Using reflection (server must have reflection enabled)
ghz --insecure \
    --call books.v1.BookService.GetBook \
    --data '{"name": "publishers/acme/books/book-1"}' \
    -n 10000 -c 50 \
    localhost:9090
```

ghz reports: requests/second, latency percentiles (p50/p95/p99/p999), status code distribution. The key metric for capacity planning is p99 latency at target throughput, not average latency.

---

## 7. gRPC Through Envoy and Istio

```
ASCII: gRPC in an Istio service mesh

   Client Pod                              Server Pod
   ┌─────────────────────┐                ┌─────────────────────┐
   │  App                │                │  App                │
   │  gRPC client        │                │  gRPC server :9090  │
   │       │             │                │       │             │
   │       ▼             │                │       ▲             │
   │  Envoy sidecar      │                │  Envoy sidecar      │
   │  :15001 (outbound)  │                │  :15006 (inbound)   │
   │       │             │                │       │             │
   └───────┼─────────────┘                └───────┼─────────────┘
           │  HTTP/2 h2c (within mesh)             │
           └───────────────────────────────────────┘
              Envoy terminates TLS (mTLS via SPIFFE)
              Envoy adds headers: x-forwarded-for, x-envoy-*
              Envoy enforces AuthorizationPolicy (gRPC method-level)
```

Key Istio/Envoy behaviors with gRPC:

**gRPC-specific load balancing:** Envoy understands gRPC's HTTP/2 stream multiplexing and load-balances at the per-RPC (stream) level, not per-connection. Configure `trafficPolicy.loadBalancer.simple: ROUND_ROBIN` in a VirtualService.

**Retries in Envoy:** Istio VirtualService retries apply to gRPC:
```yaml
apiVersion: networking.istio.io/v1beta1
kind: VirtualService
metadata:
  name: bookservice
spec:
  hosts:
  - bookservice
  http:
  - retries:
      attempts: 3
      perTryTimeout: 2s
      retryOn: "cancelled,connect-failure,retriable-4xx,retriable-status-codes"
      retryRemoteStatuses: "14"  # gRPC UNAVAILABLE = HTTP/2 status 14
    timeout: 10s
    route:
    - destination:
        host: bookservice
        port:
          number: 9090
```

**AuthorizationPolicy for gRPC methods:**
```yaml
apiVersion: security.istio.io/v1beta1
kind: AuthorizationPolicy
metadata:
  name: bookservice-authz
spec:
  selector:
    matchLabels:
      app: bookservice
  rules:
  - from:
    - source:
        principals: ["cluster.local/ns/default/sa/frontend"]
  - to:
    - operation:
        paths: ["/books.v1.BookService/GetBook", "/books.v1.BookService/ListBooks"]
        methods: ["POST"]  # gRPC is always POST
```

**h2c inside the mesh:** Services communicate over cleartext HTTP/2 (h2c) inside the mesh — Envoy terminates mTLS at the sidecar level. Your Go gRPC server should listen on plain TCP, not TLS, when running in an Istio-injected namespace.

---

## 8. Graceful Shutdown

```go
func main() {
    srv := grpc.NewServer()
    pb.RegisterBookServiceServer(srv, &bookServer{})
    healthpb.RegisterHealthServer(srv, healthSrv)

    lis, err := net.Listen("tcp", ":9090")
    if err != nil {
        log.Fatal(err)
    }

    // Start serving in background
    go func() {
        if err := srv.Serve(lis); err != nil && err != grpc.ErrServerStopped {
            log.Fatalf("serve: %v", err)
        }
    }()

    // Wait for shutdown signal
    quit := make(chan os.Signal, 1)
    signal.Notify(quit, syscall.SIGTERM, syscall.SIGINT)
    <-quit

    // Signal readiness probe NOT_SERVING so LB stops sending new requests
    healthSrv.SetServingStatus("", healthpb.HealthCheckResponse_NOT_SERVING)

    // Give in-flight RPCs time to complete (Kubernetes terminationGracePeriodSeconds)
    ctx, cancel := context.WithTimeout(context.Background(), 25*time.Second)
    defer cancel()

    done := make(chan struct{})
    go func() {
        srv.GracefulStop() // blocks until all active RPCs finish
        close(done)
    }()

    select {
    case <-done:
        log.Println("server gracefully stopped")
    case <-ctx.Done():
        log.Println("shutdown timeout — forcing stop")
        srv.Stop()
    }
}
```

Kubernetes sends SIGTERM and waits `terminationGracePeriodSeconds` (default 30s) before SIGKILL. The sequence:
1. SIGTERM arrives → mark NOT_SERVING (stops readiness probe)
2. `GracefulStop()` drains in-flight RPCs
3. After drain (or timeout), close the listener

Set `terminationGracePeriodSeconds: 35` (5s longer than the app timeout) so Kubernetes doesn't SIGKILL before the app finishes draining.

---

## Debugging

**grpcurl — the Swiss army knife:**
```bash
# List services (needs reflection)
grpcurl -plaintext localhost:9090 list

# Call with JSON body
grpcurl -plaintext -d '{"name":"publishers/acme/books/book-1"}' \
  localhost:9090 books.v1.BookService/GetBook

# Add metadata headers (e.g., auth token)
grpcurl -plaintext \
  -H 'authorization: Bearer my-token' \
  -d '{}' \
  localhost:9090 books.v1.BookService/ListBooks

# Server streaming: messages printed as they arrive
grpcurl -plaintext -d '{"parent":"publishers/acme"}' \
  localhost:9090 books.v1.BookService/WatchBooks

# Verbose — shows HTTP/2 frames
grpcurl -plaintext -v -d '{}' localhost:9090 grpc.health.v1.Health/Check
```

**Inspect the wire with tcpdump + Wireshark:**
```bash
# Capture gRPC traffic on port 9090 (h2c only — TLS won't decode without keys)
tcpdump -i lo -w /tmp/grpc.pcap port 9090
# Open in Wireshark: Analyze → Decode As → HTTP2
# Wireshark understands gRPC/protobuf if you load the .proto FileDescriptorSet
```

**grpc-health-probe for init containers:**
```bash
# In a Kubernetes job init container
grpc_health_probe -addr=bookservice:9090 -service=books.v1.BookService
```

**Channel state machine for debugging client connectivity:**
```
IDLE ──connect──> CONNECTING ──success──> READY
                       │                    │
                   failure              failure
                       │                    │
                       └────────────> TRANSIENT_FAILURE
                                            │
                                       backoff expiry
                                            │
                                       CONNECTING
                       │
                     all servers gone
                       ▼
                     SHUTDOWN
```

Print the state in Go:
```go
// Print channel state every second
go func() {
    for {
        time.Sleep(1 * time.Second)
        fmt.Println("channel state:", conn.GetState())
    }
}()
```

---

## Checkpoint

**Q1: Why should you disable gRPC reflection in a public-facing production service?**
A: Reflection exposes your full service schema — all method names, request/response message structures, and enum values. An attacker can enumerate all RPC endpoints and understand the data model without having your .proto files. Disable it on the public API; keep it on internal services where tooling convenience outweighs exposure risk.

**Q2: What does `GracefulStop()` guarantee that `Stop()` does not?**
A: `GracefulStop()` stops accepting new connections and RPCs but waits for all in-flight RPCs to complete before closing the server. `Stop()` forcibly closes all connections, potentially sending RST_STREAM to active streaming RPCs and causing clients to see a `UNAVAILABLE` or `CANCELLED` error.

**Q3: Why does Istio's gRPC load balancing require `type: HTTP2` or `appProtocol: grpc` on the Service port?**
A: Envoy needs to know that traffic on port 9090 is HTTP/2 so it can load-balance at the stream (RPC) level, not the connection level. Without this hint, Envoy treats it as opaque TCP and routes per-connection, negating L7 load balancing. Set `appProtocol: grpc` on the Service port to give Istio this hint.

**Q4: What's the advantage of cursor-based pagination in `grpcurl` testing?**
A: When testing a List method with grpcurl, the `next_page_token` from the first response is passed to the second call, so you can page through results manually. Offset pagination would require you to track the offset yourself and doesn't survive server-side data changes between pages.

**Q5: What is the gRPC-Gateway double-serving pattern and when is it used?**
A: Running both the gRPC server (port 9090) and the HTTP/JSON gateway (port 8080) in the same process. Used when you want REST endpoints for external consumers (browsers, CLI tools, third-party integrations) while microservices communicate directly over gRPC. The gateway is the translation layer between the two worlds, with zero business logic.
