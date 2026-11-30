# Deadline Propagation Across Hops

An incident post-mortem opens:

> *"User-facing request timed out at T+5s (the browser's timeout). Meanwhile, our tracing showed
> service C was still processing at T+8s — 3 seconds after the user gave up. It then successfully
> responded to B, which responded to A, which tried to respond to the already-closed client
> connection. We wasted 3 server-seconds on a result nobody wanted. Root cause: service B
> created a new 10-second timeout instead of propagating the caller's deadline."*

Deadline propagation is not optional. When a user's request expires, every hop in the chain
must stop working immediately. This challenge builds the three-hop chain and forces you to
wire it correctly.

---

## Background: Deadlines vs Timeouts

A **timeout** is a duration: "wait at most 5 seconds." A **deadline** is an absolute time: "this must
complete by 2024-01-15T10:30:05.123Z."

When you call `context.WithTimeout(ctx, 5*time.Second)`, you are computing
`deadline = now + 5s` and storing it in the context. When that context is passed to a gRPC call,
gRPC serializes the deadline as a `grpc-timeout` header. The receiving service calls
`context.WithDeadline(background, receivedDeadline)` to reconstruct the absolute deadline.

**The key insight**: if service B receives a deadline of `T+1s` and creates
`context.WithTimeout(context.Background(), 2*time.Second)`, B's downstream calls now have a
deadline of `now + 2s` — which could be `T+3s`. B just gave C 2 extra seconds that the caller
never authorized.

Correct propagation: pass `ctx` from the incoming RPC directly to the outgoing call.

```
Client sets deadline T+1s
  ↓
Service A receives ctx with deadline T+1s
  calls B with the SAME ctx → deadline T+1s travels in grpc-timeout header
    ↓
Service B receives ctx with deadline T+1s
  calls C with the SAME ctx → deadline T+1s travels again
    ↓
Service C starts slow work
  ctx.Done() fires at T+1s → C returns ctx.Err()
  ← DEADLINE_EXCEEDED propagates back up the chain
```

---

## Context

```
~/.kube-dojo-work/course-45/04-deadline-propagation/
├── go.mod
├── pipeline.proto        ← ServiceA, ServiceB, ServiceC each have Process()
├── pipeline.pb.go        ← generated
├── pipeline_grpc.pb.go   ← generated
├── server_a.go           ← YOUR FILE: implement ServerA.Process()
├── server_b.go           ← YOUR FILE: implement ServerB.Process()
├── server_c.go           ← PROVIDED: a slow leaf (SleepDuration configurable)
└── pipeline_test.go      ← visible tests
```

```bash
bash courses/course-45-grpc-protobuf/challenges/04-deadline-propagation/setup.sh
```

---

## Mission

Implement `Process()` in **both** `server_a.go` and `server_b.go`.

Each implementation should:
1. Call the downstream client (`s.BClient` for A, `s.CClient` for B) with `ctx` passed directly
2. Return the downstream response and error unchanged
3. Never create a new context (no `context.Background()`, no `context.WithTimeout(context.Background(), ...)`)

The pattern is the same for both:
```go
func (s *ServerA) Process(ctx context.Context, req *ProcessRequest) (*ProcessResponse, error) {
    return s.BClient.Process(ctx, req)
}
```

---

## What `verify.sh` Checks

1. **Happy path**: C responds in 10ms with 2s deadline → succeeds
2. **Deadline propagates**: C sleeps 300ms, deadline is 100ms → `DEADLINE_EXCEEDED` or `CANCELED`
3. **Deadline NOT reset**: C sleeps 1s, deadline is 100ms, call must fail in ~100ms (not ~1s)
4. **No goroutine leak**: 5 deadline-exceeded calls → goroutine count stays stable

```bash
bash courses/course-45-grpc-protobuf/challenges/04-deadline-propagation/verify.sh
```

---

## Why Goroutine Leaks Happen

A goroutine leak in this pattern occurs when a service starts async work inside a handler
and doesn't respect context cancellation:

```go
// WRONG: goroutine leak
func (s *ServerB) Process(ctx context.Context, req *ProcessRequest) (*ProcessResponse, error) {
    ch := make(chan *ProcessResponse)
    go func() {
        resp, _ := s.CClient.Process(context.Background(), req) // new context, ignores deadline
        ch <- resp
    }()
    select {
    case resp := <-ch:
        return resp, nil
    case <-ctx.Done():
        return nil, ctx.Err()
        // The goroutine above is still running and blocked on s.CClient.Process(Background)
        // ch is never read → goroutine leaks until C finishes (possibly minutes later)
    }
}
```

The fix: pass `ctx` to the downstream call. When `ctx` is cancelled, the gRPC call returns,
the goroutine unblocks, sends to `ch`, and exits.

---

## Deadline Budget Arithmetic

In production, intermediate services sometimes trim the deadline to leave budget for local overhead:

```go
func (s *ServerA) Process(ctx context.Context, req *ProcessRequest) (*ProcessResponse, error) {
    deadline, ok := ctx.Deadline()
    if ok && time.Until(deadline) < 50*time.Millisecond {
        return nil, status.Error(codes.DeadlineExceeded, "insufficient budget for A")
    }
    return s.BClient.Process(ctx, req)
}
```

This "budget guard" prevents A from making a call to B when there's not enough time left for
the round trip. The 50ms threshold is a local policy decision based on observed latency of the
A→B call. Without it, A might send the request and B might start processing before seeing
the deadline, wasting work.

For this challenge, the simple version (direct ctx propagation) is sufficient. The budget guard
is an optimization for production systems.
