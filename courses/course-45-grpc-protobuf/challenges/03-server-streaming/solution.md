# Solution: Server Streaming — Watch Feed

## The Implementation

```go
// server.go
package watch03

import (
	"fmt"

	"google.golang.org/grpc/codes"
	"google.golang.org/grpc/status"
)

type Server struct {
	UnimplementedWatchServiceServer
}

func NewServer() *Server {
	return &Server{}
}

func (s *Server) Watch(req *WatchRequest, stream WatchService_WatchServer) error {
	if req.Count <= 0 || req.Count > 1000 {
		return status.Errorf(codes.InvalidArgument,
			"count must be in [1, 1000], got %d", req.Count)
	}

	for i := int32(1); i <= req.Count; i++ {
		evt := &WatchEvent{
			Seq:     i,
			Label:   req.Label,
			Payload: fmt.Sprintf("event-%d", i),
		}
		if err := stream.Send(evt); err != nil {
			return err
		}
	}
	return nil
}
```

## Why each piece is correct

**Input validation first**: Check `Count` before entering the send loop. Returning `status.Errorf` with `codes.InvalidArgument` sends a `grpc-status: 3` trailer to the client. The client's first `Recv()` call returns this error.

**`stream.Send(evt)` error propagation**: If the client cancels or disconnects, `Send()` returns a non-nil error (usually context cancellation). Returning that error immediately stops the loop — the gRPC framework closes the stream. Never ignore `Send()` errors in a loop.

**`return nil` at the end**: This is how the server signals normal stream termination. gRPC translates this to a `grpc-status: 0` trailer in an HTTP/2 HEADERS frame. The client's `Recv()` returns `io.EOF`.

**No explicit `CloseSend()`**: For server-streaming, the server never calls `CloseSend()` — it doesn't have that method. `CloseSend()` is only for client-side streaming (the client tells the server it's done sending). The server closes by returning from the handler.

## The streaming sequence diagram

```
Client                           Server handler
  |-- Watch(count=3, label=x) -->|
  |                              | loop i=1: Send(seq=1,payload="event-1")
  |<--- WatchEvent(seq=1) -------|
  |                              | loop i=2: Send(seq=2,payload="event-2")
  |<--- WatchEvent(seq=2) -------|
  |                              | loop i=3: Send(seq=3,payload="event-3")
  |<--- WatchEvent(seq=3) -------|
  |                              | return nil
  |<--- grpc-status: 0 trailers--|
  | Recv() returns io.EOF        |
```

## Common mistakes

**Calling `stream.Context().Done()` in a select**: Not needed for a simple send loop. The `Send()` call itself returns an error when the context is cancelled. Explicitly selecting on `Done()` adds complexity without benefit here.

**Returning `io.EOF` instead of `nil`**: `io.EOF` from a server handler sends `grpc-status: 2` (UNKNOWN) to the client, not a clean close. Always return `nil` for normal termination.

**Forgetting the payload format**: The verifier checks `fmt.Sprintf("event-%d", i)` exactly. "event-01" or "Event-1" would fail.
