# Solution: Deadline Propagation Across Hops

## The Implementation

Both services have the same one-line pattern:

```go
// server_a.go
package deadline04

import "context"

type ServerA struct {
	UnimplementedServiceAServer
	BClient ServiceBClient
}

func NewServerA(bClient ServiceBClient) *ServerA {
	return &ServerA{BClient: bClient}
}

func (s *ServerA) Process(ctx context.Context, req *ProcessRequest) (*ProcessResponse, error) {
	return s.BClient.Process(ctx, req)
}
```

```go
// server_b.go
package deadline04

import "context"

type ServerB struct {
	UnimplementedServiceBServer
	CClient ServiceCClient
}

func NewServerB(cClient ServiceCClient) *ServerB {
	return &ServerB{CClient: cClient}
}

func (s *ServerB) Process(ctx context.Context, req *ProcessRequest) (*ProcessResponse, error) {
	return s.CClient.Process(ctx, req)
}
```

## Why it's correct

**Direct ctx propagation**: gRPC extracts the deadline from `ctx` and serializes it as a `grpc-timeout` header in the outgoing request. The receiving service reconstructs an absolute deadline from this header. Passing `ctx` directly is both correct and the minimum necessary.

**Return upstream errors unchanged**: `return s.BClient.Process(ctx, req)` returns the error from B (which may have originated in C) without wrapping or transforming it. The status code and message propagate intact from C → B → A → client.

**No goroutine allocation**: The simple propagation pattern has no goroutines. The function blocks on the downstream call and returns when it completes. This inherently avoids goroutine leaks because there's nothing running in the background.

## The goroutine leak test

The hidden test `TestChain_no_goroutine_leak` measures `runtime.NumGoroutine()` before and after 5 deadline-exceeded calls. If `server_a.go` or `server_b.go` launches goroutines that don't exit on context cancellation, the count grows. The test allows slack of +10 goroutines for gRPC-internal goroutines that have their own lifecycle.

## The timing test

`TestChain_does_not_reset_deadline` measures elapsed time:
- C sleeps 1 second
- Client deadline is 100ms
- If deadline propagates correctly: call returns in ~100ms with DEADLINE_EXCEEDED
- If deadline is reset (e.g., `context.Background()` used): call waits 1 full second

The test fails if elapsed > 500ms, catching the "reset deadline" bug.

## What gRPC-timeout looks like on the wire

When `context.WithTimeout(ctx, 100*time.Millisecond)` is passed to a gRPC call:

```
HTTP/2 HEADERS frame:
  :method: POST
  :path: /pipeline.v1.ServiceA/Process
  content-type: application/grpc
  grpc-timeout: 100000u    ← microseconds (100ms = 100000µs)
```

The receiving server reconstructs: `deadline = now + 100000µs`. Each hop reduces the
remaining budget by the network round-trip and processing time. If you trace a chain of
hops with the same deadline, you'll see `grpc-timeout` values decreasing at each hop.
