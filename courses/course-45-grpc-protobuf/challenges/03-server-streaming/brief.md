# Server Streaming: Watch Feed

An on-call shift handoff message:

> *"The metrics pipeline fan-out is built on polling. Every consumer calls a REST endpoint every 5 seconds.
> At 200 consumers × 100 services, that's 4000 req/s of pure overhead. We want to replace it with a
> server-streaming gRPC `Watch` endpoint — one connection per consumer per service, server pushes
> events as they happen. First step: implement the streaming scaffold so we can test the lifecycle."*

Server-streaming RPCs are where gRPC starts to separate from REST. The server keeps the HTTP/2 stream
open and pushes frames as data is ready. The client reads from the stream with `Recv()` until it gets
`io.EOF` (normal close) or an error. No polling, no long-polling hacks, no WebSocket upgrade.

---

## Context

```
~/.kube-dojo-work/course-45/03-server-streaming/
├── go.mod
├── watch.proto              ← the contract
├── watch.pb.go              ← generated
├── watch_grpc.pb.go         ← generated: WatchServiceServer, WatchService_WatchServer
├── server.go                ← YOUR FILE: implement Watch()
└── server_test.go           ← visible smoke tests
```

```bash
bash courses/course-45-grpc-protobuf/challenges/03-server-streaming/setup.sh
```

---

## The Proto Contract

```proto
service WatchService {
  rpc Watch(WatchRequest) returns (stream WatchEvent);
}

message WatchRequest {
  int32  count = 1;  // events to emit, [1, 1000]
  string label = 2;  // propagated to every event
}

message WatchEvent {
  int32  seq     = 1;  // 1, 2, 3, ..., count
  string label   = 2;  // from request
  string payload = 3;  // "event-{seq}"
}
```

The generated server interface for a server-streaming RPC:
```go
type WatchServiceServer interface {
    Watch(*WatchRequest, WatchService_WatchServer) error
    mustEmbedUnimplementedWatchServiceServer()
}

type WatchService_WatchServer interface {
    Send(*WatchEvent) error
    grpc.ServerStream
}
```

Note: the streaming method does NOT take a `context.Context` argument. The context is available via `stream.Context()`.

---

## Mission

Implement `Watch()` in `server.go`:

| Condition | Required behavior |
|-----------|-------------------|
| `req.Count <= 0` or `req.Count > 1000` | Return `codes.InvalidArgument` |
| Normal case | Emit exactly `count` events |
| Event N | `seq=N`, `label=req.Label`, `payload=fmt.Sprintf("event-%d", N)` |
| After last event | Return `nil` (signals clean stream close → client sees `io.EOF`) |
| `stream.Send()` returns error | Return that error immediately (client disconnected) |

---

## What `verify.sh` Checks

1. `Watch(count=1)` → one event with `seq=1`, `label`, `payload="event-1"`, then `io.EOF`
2. `Watch(count=50)` → events 1–50 in order, correct `seq` and `payload`
3. `Watch(label="myservice-prod")` → every event has the correct label
4. `Watch(count=0)` → `INVALID_ARGUMENT`
5. `Watch(count=-1)` → `INVALID_ARGUMENT`
6. `Watch(count=1001)` → `INVALID_ARGUMENT`
7. Exact count: stream closes after exactly `count` events, not one more or fewer

```bash
bash courses/course-45-grpc-protobuf/challenges/03-server-streaming/verify.sh
```

---

## Streaming Lifecycle and Error Handling

The server-streaming RPC has an asymmetric lifecycle:

```
Client                                 Server
  |-- Watch(WatchRequest) ------------->|
  |                                     | stream.Send(event 1)
  |<------------ WatchEvent(seq=1) -----|
  |                                     | stream.Send(event 2)
  |<------------ WatchEvent(seq=2) -----|
  |                                     |   ...
  |                                     | stream.Send(event N)
  |<------------ WatchEvent(seq=N) -----|
  |                                     | return nil
  |<------------- grpc-status: 0 -------|  (HTTP/2 HEADERS with grpc-status=0)
  | stream.Recv() returns io.EOF        |
```

If the server returns a non-nil error, gRPC encodes it as a `grpc-status` trailer. The client's `Recv()` returns that error (e.g., `codes.InvalidArgument`).

The backpressure mechanism: `stream.Send()` blocks if the HTTP/2 flow control window is full (the client isn't reading fast enough). This is why sending on streaming RPCs should be in a goroutine or with a timeout in production — a slow consumer can stall the sender.

---

## Why Server-Streaming

**Use server-streaming when:**
- Server has data to push proactively (live feeds, event subscriptions, log tails)
- Result set is too large to fit in one message (paginate via streaming)
- Low-latency first-byte matters more than complete-response latency

**Do NOT use server-streaming when:**
- Request-response semantics are sufficient (use unary)
- Client also needs to stream data to server (use bidi)
- You need fan-out to multiple clients (use a pub/sub system; gRPC streams are point-to-point)
