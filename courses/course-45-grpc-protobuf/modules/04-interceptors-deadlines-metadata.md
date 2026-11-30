# Interceptors, Deadlines, and Metadata

> Uber's Go microservices framework includes a standard interceptor stack for every gRPC service: auth token validation, request logging, OpenTelemetry trace propagation, circuit breaking, and rate limiting. All of this runs before the handler sees the request. The handler contains only business logic. This separation — cross-cutting concerns in interceptors, domain logic in handlers — is what makes a 200-service fleet maintainable.

Interceptors are gRPC's middleware. Deadlines are the distributed systems safety valve. Metadata is the HTTP headers equivalent. Together they form the operational layer that separates production systems from prototypes.

---

## 1. Unary Interceptors

A `grpc.UnaryServerInterceptor` wraps every unary RPC:

```go
type UnaryServerInterceptor func(
    ctx     context.Context,
    req     any,
    info    *grpc.UnaryServerInfo,
    handler grpc.UnaryHandler,
) (any, error)
```

- `ctx`: incoming context — carries deadline, metadata, cancellation
- `req`: the decoded request message (use type assertion if you need field access)
- `info.FullMethod`: `"/package.Service/Method"` — the full RPC path
- `handler(ctx, req)`: call this to continue the chain (or not, to short-circuit)

**Registering interceptors:**
```go
srv := grpc.NewServer(
    // Single interceptor
    grpc.UnaryInterceptor(authInterceptor),
    
    // Multiple interceptors — applied in order: auth, then log, then metrics
    // Use grpc.ChainUnaryInterceptor instead of multiple UnaryInterceptor calls:
    grpc.ChainUnaryInterceptor(
        authInterceptor,
        loggingInterceptor,
        metricsInterceptor,
    ),
)
```

**Client-side unary interceptor:**
```go
type UnaryClientInterceptor func(
    ctx     context.Context,
    method  string,
    req, reply any,
    cc     *grpc.ClientConn,
    invoker grpc.UnaryInvoker,
    opts   ...grpc.CallOption,
) error

conn, _ := grpc.NewClient(addr,
    grpc.WithTransportCredentials(insecure.NewCredentials()),
    grpc.WithChainUnaryInterceptor(
        clientAuthInterceptor, // attaches token to outgoing requests
        clientLoggingInterceptor,
    ),
)
```

---

## 2. Stream Interceptors

For streaming RPCs, the interceptor wraps stream creation, not individual messages:

```go
type StreamServerInterceptor func(
    srv     any,
    stream  grpc.ServerStream,
    info    *grpc.StreamServerInfo,
    handler grpc.StreamHandler,
) error

// info.FullMethod: "/package.Service/Method"
// info.IsClientStream: true for client-streaming + bidi
// info.IsServerStream: true for server-streaming + bidi
```

For per-message logging in streams, wrap `grpc.ServerStream`:

```go
type wrappedStream struct {
    grpc.ServerStream
    logger *slog.Logger
    method string
}

func (w *wrappedStream) RecvMsg(m any) error {
    err := w.ServerStream.RecvMsg(m)
    w.logger.Debug("recv", "method", w.method, "error", err)
    return err
}

func (w *wrappedStream) SendMsg(m any) error {
    err := w.ServerStream.SendMsg(m)
    w.logger.Debug("send", "method", w.method, "error", err)
    return err
}

func streamLoggingInterceptor(logger *slog.Logger) grpc.StreamServerInterceptor {
    return func(srv any, stream grpc.ServerStream, info *grpc.StreamServerInfo, handler grpc.StreamHandler) error {
        ws := &wrappedStream{ServerStream: stream, logger: logger, method: info.FullMethod}
        return handler(srv, ws)
    }
}
```

---

## 3. Practical Interceptor: Logging

```go
func loggingInterceptor(logger *slog.Logger) grpc.UnaryServerInterceptor {
    return func(ctx context.Context, req any, info *grpc.UnaryServerInfo, handler grpc.UnaryHandler) (any, error) {
        start := time.Now()

        resp, err := handler(ctx, req)

        code := status.Code(err)
        logger.InfoContext(ctx, "grpc.unary",
            "method",      info.FullMethod,
            "duration_ms", time.Since(start).Milliseconds(),
            "code",        code.String(),
        )
        return resp, err
    }
}
```

This interceptor runs AFTER the handler (logs completion). To also log on entry:

```go
func loggingInterceptorWithEntry(logger *slog.Logger) grpc.UnaryServerInterceptor {
    return func(ctx context.Context, req any, info *grpc.UnaryServerInfo, handler grpc.UnaryHandler) (any, error) {
        logger.InfoContext(ctx, "grpc.start", "method", info.FullMethod)
        start := time.Now()

        resp, err := handler(ctx, req)
        
        logger.InfoContext(ctx, "grpc.finish",
            "method",      info.FullMethod,
            "duration_ms", time.Since(start).Milliseconds(),
            "code",        status.Code(err).String(),
            "error",       err,
        )
        return resp, err
    }
}
```

---

## 4. Practical Interceptor: Auth

```go
import (
    "context"
    "strings"
    
    "google.golang.org/grpc"
    "google.golang.org/grpc/codes"
    "google.golang.org/grpc/metadata"
    "google.golang.org/grpc/status"
)

func authInterceptor(validToken string) grpc.UnaryServerInterceptor {
    return func(ctx context.Context, req any, info *grpc.UnaryServerInfo, handler grpc.UnaryHandler) (any, error) {
        // Skip auth for health checks
        if strings.HasSuffix(info.FullMethod, "/Check") {
            return handler(ctx, req)
        }
        
        md, ok := metadata.FromIncomingContext(ctx)
        if !ok {
            return nil, status.Error(codes.Unauthenticated, "missing metadata")
        }
        
        vals := md["authorization"]
        if len(vals) == 0 {
            return nil, status.Error(codes.Unauthenticated, "missing authorization header")
        }
        
        parts := strings.SplitN(vals[0], " ", 2)
        if len(parts) != 2 || parts[0] != "Bearer" || parts[1] != validToken {
            return nil, status.Error(codes.Unauthenticated, "invalid bearer token")
        }
        
        return handler(ctx, req)
    }
}
```

---

## 5. Practical Interceptor: OpenTelemetry Tracing

```go
import (
    "go.opentelemetry.io/contrib/instrumentation/google.golang.org/grpc/otelgrpc"
    "google.golang.org/grpc"
)

// Using the official OTel gRPC contrib package:
srv := grpc.NewServer(
    grpc.StatsHandler(otelgrpc.NewServerHandler(
        otelgrpc.WithTracerProvider(tracerProvider),
        otelgrpc.WithMeterProvider(meterProvider),
    )),
)

// Client:
conn, _ := grpc.NewClient(addr,
    grpc.WithTransportCredentials(insecure.NewCredentials()),
    grpc.WithStatsHandler(otelgrpc.NewClientHandler()),
)
```

`otelgrpc` creates a span for each RPC and propagates the W3C `traceparent` header through gRPC metadata. The span records:
- `rpc.system`: `grpc`
- `rpc.service`: `echo.v1.EchoService`
- `rpc.method`: `Echo`
- `rpc.grpc.status_code`: the integer status code
- RPC duration as a histogram metric

For manual span enrichment inside a handler:
```go
import (
    "go.opentelemetry.io/otel"
    "go.opentelemetry.io/otel/attribute"
    "go.opentelemetry.io/otel/trace"
)

func (s *Server) ProcessOrder(ctx context.Context, req *OrderRequest) (*OrderResponse, error) {
    span := trace.SpanFromContext(ctx)
    span.SetAttributes(
        attribute.String("order.id", req.OrderId),
        attribute.Int64("order.amount_cents", req.AmountCents),
    )
    // ... handler logic
}
```

---

## 6. Deadlines vs Timeouts — Why Deadlines Win

A **timeout** is a duration ("wait at most N seconds"). A **deadline** is an absolute time ("this must complete by T"). The difference matters across service hops.

```go
// WRONG: each hop resets the timeout
// If A uses context.WithTimeout(context.Background(), 5s), and B does the same,
// and C does the same, the total allowed time is NOT 5s — it could be 15s.
// A timeout of 5s at A + 5s at B + 5s at C = up to 15s wasted after A's client gave up.

func (s *ServiceA) Process(ctx context.Context, req *Req) (*Resp, error) {
    // BAD: creates a NEW deadline from now instead of propagating the caller's
    bCtx, cancel := context.WithTimeout(context.Background(), 5*time.Second)
    defer cancel()
    return s.bClient.Process(bCtx, req) // loses the original deadline
}

// CORRECT: propagate the caller's context
func (s *ServiceA) Process(ctx context.Context, req *Req) (*Resp, error) {
    return s.bClient.Process(ctx, req) // deadline from caller travels as grpc-timeout
}
```

**gRPC deadline propagation mechanism**: when you call `s.bClient.Process(ctx, req)`, gRPC extracts the deadline from `ctx` and serializes it as a `grpc-timeout` header (e.g., `grpc-timeout: 4921000u` for 4.921 seconds remaining). The receiving server reconstructs `context.WithDeadline(background, receivedDeadline)`. Each hop reduces the remaining budget by its own processing + network time.

```
Client: deadline = T+5s
  Service A receives: deadline = T+5s, elapsed ~5ms, remaining ~4995ms
    → serializes grpc-timeout: 4995000u to B
  Service B receives: deadline = T+5s, elapsed ~12ms, remaining ~4988ms
    → serializes grpc-timeout: 4988000u to C
  Service C receives: deadline = T+5s, elapsed ~20ms, remaining ~4980ms
    → runs for 5000ms → hits deadline at T+5s → returns DEADLINE_EXCEEDED
  B receives: DEADLINE_EXCEEDED → returns to A
  A receives: DEADLINE_EXCEEDED → returns to client
  Client: sees DEADLINE_EXCEEDED in ~5s, as expected
```

---

## 7. Cancellation Propagation

Cancellation is the other half of context. When a client cancels (`cancel()`) or closes a connection, the gRPC stream is cancelled and the server's context signals `Done()`.

```go
func (s *Server) LongQuery(ctx context.Context, req *QueryRequest) (*QueryResponse, error) {
    resultCh := make(chan *QueryResponse, 1)
    errCh := make(chan error, 1)

    go func() {
        result, err := s.db.RunQuery(ctx, req.Query) // db driver respects ctx
        if err != nil {
            errCh <- err
            return
        }
        resultCh <- result
    }()

    select {
    case result := <-resultCh:
        return result, nil
    case err := <-errCh:
        return nil, status.Errorf(codes.Internal, "query: %v", err)
    case <-ctx.Done():
        // Client cancelled or deadline exceeded — stop the query
        return nil, status.FromContextError(ctx.Err()).Err()
    }
}
```

**`status.FromContextError(ctx.Err())`**: converts `context.DeadlineExceeded` to `codes.DeadlineExceeded` and `context.Canceled` to `codes.Canceled`. This is the idiomatic way to map context errors to gRPC status codes.

---

## 8. gRPC Metadata

Metadata is key-value pairs attached to a gRPC call. It's the equivalent of HTTP headers. Keys are strings; values are `[]string`. Keys ending in `-bin` carry binary (base64-encoded) values.

```go
import "google.golang.org/grpc/metadata"

// Client: attach metadata to an outgoing call
ctx := metadata.AppendToOutgoingContext(context.Background(),
    "x-request-id", "req-12345",
    "x-tenant-id",  "tenant-acme",
)
resp, err := client.Echo(ctx, req)

// Client: read response headers/trailers
var header, trailer metadata.MD
resp, err = client.Echo(ctx, req,
    grpc.Header(&header),
    grpc.Trailer(&trailer),
)
if err == nil {
    fmt.Println("server sent x-rate-limit:", header.Get("x-rate-limit"))
}

// Server: read incoming metadata
func (s *Server) Echo(ctx context.Context, req *EchoRequest) (*EchoResponse, error) {
    md, ok := metadata.FromIncomingContext(ctx)
    if !ok {
        return nil, status.Error(codes.Internal, "missing metadata")
    }
    requestID := md.Get("x-request-id") // returns []string
    if len(requestID) > 0 {
        // attach to log context, span, etc.
    }

    // Server: send response headers (before first data frame)
    grpc.SetHeader(ctx, metadata.Pairs("x-rate-limit", "1000"))
    
    // Server: send trailers (after last data frame)
    grpc.SetTrailer(ctx, metadata.Pairs("x-processing-time", "42ms"))

    return &EchoResponse{Message: req.Message}, nil
}
```

**Metadata key normalization**: gRPC lowercases all metadata keys. Sending `Authorization` arrives as `authorization`. Always use lowercase keys.

---

## 9. Per-RPC Credentials

For services that need per-call auth tokens (not just per-connection TLS):

```go
import "google.golang.org/grpc/credentials"

// credentials.PerRPCCredentials interface:
// GetRequestMetadata(ctx, uri string) (map[string]string, error)
// RequireTransportSecurity() bool

type bearerToken struct {
    token string
}

func (t *bearerToken) GetRequestMetadata(_ context.Context, _ ...string) (map[string]string, error) {
    return map[string]string{"authorization": "Bearer " + t.token}, nil
}

func (t *bearerToken) RequireTransportSecurity() bool {
    return false // set true to require TLS (should be true in production)
}

// Use on the client:
conn, _ := grpc.NewClient(addr,
    grpc.WithTransportCredentials(insecure.NewCredentials()),
    grpc.WithPerRPCCredentials(&bearerToken{token: "my-service-token"}),
)

// Or per-call override (overrides the connection-level credential):
resp, err := client.Echo(ctx, req,
    grpc.PerRPCCredentials(&bearerToken{token: "per-call-token"}),
)
```

---

## ASCII Diagram: Interceptor Chain (Server Side)

```
Incoming RPC Request
        │
        ▼
┌───────────────────┐
│  Auth Interceptor │  ← checks bearer token; returns UNAUTHENTICATED if invalid
│   (runs first)    │
└────────┬──────────┘
         │  handler(ctx, req)
         ▼
┌───────────────────┐
│  Log Interceptor  │  ← records method name, start time
│   (runs second)   │
└────────┬──────────┘
         │  handler(ctx, req)
         ▼
┌───────────────────┐
│  Metrics          │  ← increments RPC counter
│  Interceptor      │
└────────┬──────────┘
         │  handler(ctx, req)
         ▼
┌───────────────────┐
│  Handler          │  ← business logic
│  (actual RPC)     │
└────────┬──────────┘
         │  returns (resp, err)
         │
         ▼  (unwind — each interceptor sees the response/error)
┌───────────────────┐
│  Metrics: record  │  ← records status code, duration
│  duration         │
└────────┬──────────┘
         │
┌───────────────────┐
│  Log: record      │  ← logs completion (method + duration + code)
│  completion       │
└────────┬──────────┘
         │
┌───────────────────┐
│  Auth: nothing    │  ← auth interceptor doesn't post-process
│  to do            │
└────────┬──────────┘
         │
         ▼
      Response sent to client
```

---

## Debugging

**Dump incoming metadata in a handler (useful during development):**
```go
md, _ := metadata.FromIncomingContext(ctx)
for k, v := range md {
    slog.Debug("metadata", "key", k, "values", v)
}
```

**Inspect the interceptor chain without running the server:**
```go
// Test an interceptor in isolation
interceptor := authInterceptor("my-token")
ctx := metadata.NewIncomingContext(context.Background(),
    metadata.Pairs("authorization", "Bearer my-token"))
resp, err := interceptor(ctx, &EchoRequest{Message: "test"}, nil,
    func(ctx context.Context, req any) (any, error) {
        return &EchoResponse{Message: "ok"}, nil
    })
```

**Trace context propagation with grpcurl:**
```bash
# Send a custom traceparent header to verify OTel propagation
grpcurl -plaintext \
  -H 'traceparent: 00-4bf92f3577b34da6a3ce929d0e0e4736-00f067aa0ba902b7-01' \
  -d '{"message":"test"}' \
  localhost:9090 echo.v1.EchoService/Echo
```

---

## Checkpoint

**Q1: What is the difference between `grpc.UnaryInterceptor` and `grpc.ChainUnaryInterceptor`?**
A: `grpc.UnaryInterceptor` registers a single interceptor. If you call it multiple times, only the last one is used. `grpc.ChainUnaryInterceptor` registers multiple interceptors and applies them in order (first argument runs first). Always use `ChainUnaryInterceptor` for multiple interceptors.

**Q2: In an auth interceptor, why check `info.FullMethod` to skip health checks?**
A: Health check probes (from Kubernetes, load balancers) call `/grpc.health.v1.Health/Check`. These probes don't carry auth tokens. Requiring auth on health checks means the cluster can't perform liveness/readiness probes, breaking deployment automation.

**Q3: Why can't you use `grpc.SetHeader` after the handler returns?**
A: `grpc.SetHeader` must be called before the first response byte is sent. For unary RPCs, it must be called within the handler. For streaming RPCs, it must be called before the first `Send()`. Once data has been flushed to the wire, the HTTP/2 HEADERS frame is already sent.

**Q4: What happens if `ctx.Done()` fires before the handler returns?**
A: The context is cancelled (deadline or explicit cancel). `stream.Recv()` and `stream.Send()` calls will return errors (usually wrapping `context.DeadlineExceeded` or `context.Canceled`). The handler should detect this and return promptly. gRPC will send a `RST_STREAM` frame or error trailer to the client.

**Q5: What is `grpc.SetTrailer` for, and when is it typically used?**
A: `grpc.SetTrailer` sets metadata that is sent in the HTTP/2 HEADERS frame after the last response DATA frame (the trailer). It's used for metadata that is computed after the handler runs: total processing time, page token for the next page, debug trace IDs. Trailers are available to the client via `grpc.Trailer(&trailer)` in the CallOption.
