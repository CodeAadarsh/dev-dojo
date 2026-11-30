# The Four RPC Types

> Netflix's API gateway handles millions of RPCs per second across dozens of service types. Recommendation fetches are unary. User session events are client-streaming (a client sends bursts of events, the server acknowledges them in aggregate). Real-time feed updates are server-streaming (the server pushes content as it's available). Collaborative editing features are bidirectional (each participant streams edits; the server streams merged state back). The right streaming mode is not about preference — it's about the data flow pattern.

gRPC supports four RPC types. Each is a different relationship between the request stream and response stream. Choosing the right one is an API design decision that affects performance, backpressure, error handling, and client complexity.

---

## 1. The Four Types in Proto

```proto
syntax = "proto3";
package demo.v1;
option go_package = "example.com/demo/v1;demov1";

service StreamDemo {
  // Unary: one request, one response
  rpc GetItem(GetItemRequest) returns (GetItemResponse);

  // Server-streaming: one request, N responses
  rpc WatchItems(WatchRequest) returns (stream ItemEvent);

  // Client-streaming: N requests, one response
  rpc UploadEvents(stream EventChunk) returns (UploadSummary);

  // Bidirectional streaming: N requests, N responses (concurrent)
  rpc Sync(stream SyncMessage) returns (stream SyncMessage);
}
```

The `stream` keyword before a message type indicates that direction streams. No `stream` = unary. `stream` on response only = server-streaming. `stream` on request only = client-streaming. `stream` on both = bidirectional.

---

## 2. Unary RPC

**Pattern**: one request → one response. The simplest model.

```go
// server.go
type ItemServer struct {
    UnimplementedStreamDemoServer
    db map[string]*Item
}

func (s *ItemServer) GetItem(ctx context.Context, req *GetItemRequest) (*GetItemResponse, error) {
    item, ok := s.db[req.Id]
    if !ok {
        return nil, status.Errorf(codes.NotFound, "item %q not found", req.Id)
    }
    return &GetItemResponse{Item: item}, nil
}

// client.go
func getItem(client StreamDemoClient, id string) (*Item, error) {
    ctx, cancel := context.WithTimeout(context.Background(), 5*time.Second)
    defer cancel()
    resp, err := client.GetItem(ctx, &GetItemRequest{Id: id})
    if err != nil {
        return nil, fmt.Errorf("GetItem: %w", err)
    }
    return resp.Item, nil
}
```

**When to use unary:**
- Request-response semantics (database lookup, computation result)
- Result fits in one message
- Client needs the complete result before proceeding

**gRPC unary vs REST**: both are request-response, but gRPC unary is binary (no JSON parsing), strictly typed at compile time, and carries status codes natively. Use gRPC unary between internal microservices; use grpc-gateway to expose REST to external consumers.

---

## 3. Server-Streaming RPC

**Pattern**: one request → N responses. The server keeps the stream open and pushes messages until it closes it.

```go
// server.go
func (s *ItemServer) WatchItems(req *WatchRequest, stream StreamDemo_WatchItemsServer) error {
    // Input validation
    if req.CategoryId == "" {
        return status.Error(codes.InvalidArgument, "category_id required")
    }

    ticker := time.NewTicker(500 * time.Millisecond)
    defer ticker.Stop()

    seq := int64(0)
    for {
        select {
        case <-stream.Context().Done():
            // Client cancelled or deadline exceeded — stop cleanly
            return nil
        case t := <-ticker.C:
            seq++
            evt := &ItemEvent{
                Seq:        seq,
                CategoryId: req.CategoryId,
                Timestamp:  timestamppb.New(t),
            }
            if err := stream.Send(evt); err != nil {
                // Send failed — client disconnected or flow control error
                return err
            }
        }
    }
}

// client.go
func watchItems(ctx context.Context, client StreamDemoClient, categoryID string) error {
    stream, err := client.WatchItems(ctx, &WatchRequest{CategoryId: categoryID})
    if err != nil {
        return fmt.Errorf("WatchItems: %w", err)
    }
    for {
        evt, err := stream.Recv()
        if err == io.EOF {
            // Server closed the stream normally
            return nil
        }
        if err != nil {
            return fmt.Errorf("Recv: %w", err)
        }
        fmt.Printf("Event %d: category=%s at %s\n", evt.Seq, evt.CategoryId, evt.Timestamp.AsTime())
    }
}
```

**Flow control in server-streaming**: `stream.Send()` will block if the client's receive window is full (the client isn't reading fast enough). This is backpressure — the server cannot outrun a slow consumer. In practice, if a server-streaming handler blocks in `Send()` for a long time, it's holding up a goroutine. For high-throughput feeds, consider:
- Increasing the initial window size on both sides
- Using a channel with a bounded buffer and dropping old events when full (lossy but bounded)
- Implementing acknowledgement-based flow control at the application level

---

## 4. Client-Streaming RPC

**Pattern**: N requests → one response. The client streams data to the server; the server responds after all (or enough) data has been received.

```go
// server.go
func (s *ItemServer) UploadEvents(stream StreamDemo_UploadEventsServer) error {
    var total int64
    var firstSeq, lastSeq int64

    for {
        chunk, err := stream.Recv()
        if err == io.EOF {
            // Client finished sending — send the summary
            return stream.SendAndClose(&UploadSummary{
                TotalChunks: total,
                FirstSeq:    firstSeq,
                LastSeq:     lastSeq,
            })
        }
        if err != nil {
            return fmt.Errorf("Recv: %w", err)
        }

        total++
        if total == 1 {
            firstSeq = chunk.Seq
        }
        lastSeq = chunk.Seq
    }
}

// client.go
func uploadEvents(ctx context.Context, client StreamDemoClient, chunks []*EventChunk) (*UploadSummary, error) {
    stream, err := client.UploadEvents(ctx)
    if err != nil {
        return nil, fmt.Errorf("UploadEvents: %w", err)
    }

    for _, chunk := range chunks {
        if err := stream.Send(chunk); err != nil {
            return nil, fmt.Errorf("Send chunk %d: %w", chunk.Seq, err)
        }
    }

    // Signal end of upload and receive the summary
    summary, err := stream.CloseAndRecv()
    if err != nil {
        return nil, fmt.Errorf("CloseAndRecv: %w", err)
    }
    return summary, nil
}
```

**`stream.SendAndClose(resp)`**: server-side call that sends the response AND closes the stream. Only valid in client-streaming handlers.
**`stream.CloseAndRecv()`**: client-side call that closes the send direction AND receives the final server response. Must be called exactly once.

**When to use client-streaming:**
- Batch uploads (ML training data, bulk inserts, log file upload)
- Aggregation (sum, average, top-N over a stream of values)
- When the response depends on the entire request stream (checksum validation, consensus)

---

## 5. Bidirectional Streaming RPC

**Pattern**: N requests + N responses, fully concurrent. Both sides send independently. Neither side waits for the other to finish before continuing.

```go
// server.go — the critical insight: use two goroutines
func (s *ItemServer) Sync(stream StreamDemo_SyncServer) error {
    ch := make(chan *SyncMessage, 32)

    // Recv goroutine: drain incoming messages
    recvErr := make(chan error, 1)
    go func() {
        defer close(ch)
        for {
            msg, err := stream.Recv()
            if err == io.EOF {
                recvErr <- nil
                return
            }
            if err != nil {
                recvErr <- err
                return
            }
            select {
            case ch <- msg:
            case <-stream.Context().Done():
                recvErr <- stream.Context().Err()
                return
            }
        }
    }()

    // Send loop: echo each received message back
    for msg := range ch {
        reply := &SyncMessage{
            Id:      msg.Id,
            Payload: "echo:" + msg.Payload,
        }
        if err := stream.Send(reply); err != nil {
            return err
        }
    }

    return <-recvErr
}

// client.go
func syncSession(ctx context.Context, client StreamDemoClient) error {
    stream, err := client.Sync(ctx)
    if err != nil {
        return fmt.Errorf("Sync: %w", err)
    }

    // Send goroutine
    sendDone := make(chan error, 1)
    go func() {
        for i := 0; i < 5; i++ {
            if err := stream.Send(&SyncMessage{Id: fmt.Sprintf("msg-%d", i), Payload: "data"}); err != nil {
                sendDone <- err
                return
            }
        }
        // Signal end of client send side
        sendDone <- stream.CloseSend()
    }()

    // Recv loop in main goroutine
    var recvErr error
    for {
        msg, err := stream.Recv()
        if err == io.EOF {
            break
        }
        if err != nil {
            recvErr = err
            break
        }
        fmt.Printf("Received: %s\n", msg.Payload)
    }

    // Wait for send to complete
    if err := <-sendDone; err != nil && recvErr == nil {
        recvErr = err
    }
    return recvErr
}
```

**`stream.CloseSend()`**: client-side call that closes the send direction. The server's `Recv()` returns `io.EOF` when this is received. The server→client direction stays open until the server returns from the handler.

---

## 6. Decision Matrix

```
                    ONE RESPONSE    MANY RESPONSES
ONE REQUEST        │  Unary         │  Server-streaming
                   │  (most common) │  (live feeds, subscriptions)
───────────────────┼────────────────┼──────────────────────────────
MANY REQUESTS      │  Client-stream │  Bidi-streaming
                   │  (batch ingest)│  (chat, collaborative editing)
```

Additional guidance:

| Situation | Type | Reason |
|---|---|---|
| Cache lookup, computation | Unary | Simple request-response |
| Event subscription, log tail | Server-streaming | Server pushes as events arrive |
| File/batch upload | Client-streaming | Client streams data, server acknowledges when done |
| Real-time collaboration, game state | Bidi | Both sides produce independently |
| Replace polling (5s interval) | Server-streaming | Server pushes on change, eliminating polling overhead |

**Avoid bidi streaming when server-streaming suffices.** Bidi requires concurrent goroutines on both sides and is harder to test. If only the server produces multiple messages (the client just subscribes), use server-streaming.

---

## 7. Stream Lifecycle and Error Handling

```
ASCII: Stream lifecycle — all four types

Unary:
  Client: Send(req)─────────────────────────────────────────> Server
  Server: <─────────────────────────────────────Send(resp)── Handler returns

Server-streaming:
  Client: Send(req)─────────────────────────────────────────> Server
  Server: <──────Send(evt1)──Send(evt2)──...──Send(evtN)─── return nil
          Client Recv() → evt1, evt2, ..., evtN, then io.EOF

Client-streaming:
  Client: Send(ch1)──Send(ch2)──...──Send(chN)──CloseSend()──> Server
  Server: Recv()→ch1, Recv()→ch2, ..., Recv()→io.EOF
          <──────────────────────────────────── SendAndClose(summary)

Bidi-streaming:
  Client: Send(a1)──────────────Send(a2)──────── CloseSend()──> Server
  Server:         <──Send(b1)──Send(b2)──────────────────────── return nil
          Both sides concurrent; either can close their send direction
```

**Common errors and their meaning:**

| Error | Context | Meaning |
|---|---|---|
| `stream.Send()` returns `io.EOF` | Server-streaming send | Client closed the stream from their side |
| `stream.Recv()` returns `io.EOF` | Any Recv call | Normal end of the stream (clean close) |
| `stream.Recv()` returns non-io.EOF error | Any Recv call | Stream error (deadline, cancel, server error) |
| `codes.Unavailable` on `stream.Send` | Any streaming | Connection lost; consider reconnect with retry |

---

## Debugging

**Trace all four stream types with grpcurl:**
```bash
# Unary
grpcurl -plaintext -d '{"id":"item-1"}' localhost:9090 demo.v1.StreamDemo/GetItem

# Server-streaming (each message prints as it arrives)
grpcurl -plaintext -d '{"category_id":"electronics"}' \
  localhost:9090 demo.v1.StreamDemo/WatchItems

# Client-streaming (send multiple messages from a JSON array)
printf '{"seq":1}\n{"seq":2}\n{"seq":3}' | \
  grpcurl -plaintext -d @ localhost:9090 demo.v1.StreamDemo/UploadEvents

# Bidi-streaming
printf '{"id":"a","payload":"hello"}\n{"id":"b","payload":"world"}' | \
  grpcurl -plaintext -d @ localhost:9090 demo.v1.StreamDemo/Sync
```

**Check for goroutine leaks in streaming handlers:**
```go
import (
    "net/http"
    _ "net/http/pprof"
)
// Add to main():
go http.ListenAndServe(":6060", nil)
// Check goroutines: curl localhost:6060/debug/pprof/goroutine?debug=2
```

**Simulate flow control pressure:**
```go
// Add an artificial slow reader on the client to trigger Send() blocking
time.Sleep(10 * time.Millisecond) // in the client Recv loop
// Then observe server-side Send() latency in traces
```

---

## Checkpoint

**Q1: In a client-streaming handler, when should you call `stream.SendAndClose()` vs returning an error?**
A: Call `stream.SendAndClose(resp)` when you've successfully processed all client chunks and want to send the success response. Return a non-nil error (e.g., `status.Error(codes.Internal, "db write failed")`) when processing failed — this sends a gRPC error to the client instead of a response. The client's `CloseAndRecv()` returns that error.

**Q2: Why can't you call `stream.Send()` and `stream.Recv()` in the same goroutine in a bidi handler?**
A: They both operate on the same HTTP/2 stream and can deadlock. If `Send()` blocks (flow control window full) and `Recv()` is never called, the client can't drain the server→client window, so `Send()` never unblocks. The recv goroutine must run concurrently to keep draining the client→server direction regardless of send state.

**Q3: What is `stream.Context()` for in a streaming handler?**
A: `stream.Context()` returns the context associated with the RPC stream. It carries the deadline (from `grpc-timeout`), cancellation signal, and metadata. In a long-running streaming handler, check `stream.Context().Done()` to exit cleanly when the client cancels or the deadline expires. Without this check, a streaming handler could spin forever after the client disconnects.

**Q4: Why is server-streaming preferred over polling for event feeds?**
A: Polling creates O(clients × polling_interval) RPC calls, all of which may return empty responses. Server-streaming creates O(clients) persistent connections; the server pushes data only when it's available. At 200 clients × 5s polling, you have 40 req/s of wasted traffic. With server-streaming, you have 200 persistent HTTP/2 streams and near-zero overhead between events.

**Q5: A client calls `stream.CloseSend()`. Can the server still call `stream.Send()` after this?**
A: Yes. `CloseSend()` closes the client→server direction only. The server→client direction (what `stream.Send()` writes) is still open until the server handler returns. This is how bidi streaming achieves full-duplex: either side can close their send direction independently.
