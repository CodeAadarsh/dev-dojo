# Solution: Bidirectional Streaming — Chat Echo

## The Implementation

```go
// server.go
package chat07

import (
	"io"
)

type ChatServer struct {
	UnimplementedChatServiceServer
}

func NewChatServer() *ChatServer {
	return &ChatServer{}
}

func (s *ChatServer) Chat(stream ChatService_ChatServer) error {
	ch := make(chan *ChatMessage, 16) // buffered to reduce goroutine contention

	// Recv goroutine: reads from client, forwards to channel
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

	// Send loop: reads from channel, echoes to client
	for msg := range ch {
		if err := stream.Send(msg); err != nil {
			return err
		}
	}

	// Channel closed — recv goroutine finished
	return <-recvErr
}
```

## Why each piece is correct

**Two goroutines**: The recv goroutine runs `Recv()` independently of the send loop. Even when `Send()` is blocked on flow control, the recv goroutine continues draining the client→server HTTP/2 window. This prevents the deadlock that occurs when both sides wait for the other.

**Buffered channel (capacity 16)**: Allows the recv goroutine to read ahead without blocking. If the send goroutine is momentarily slow, the recv goroutine can queue up to 16 messages before blocking. This reduces goroutine handoff overhead at the cost of a small memory allocation.

**`close(ch)` via `defer`**: When the recv goroutine exits (on `io.EOF` or error), it closes the channel. The send loop `for msg := range ch` exits cleanly when the channel is closed. This is the idiomatic Go pattern for signaling a range loop to stop.

**`recvErr` channel**: The recv goroutine communicates its exit reason (nil for clean EOF, error otherwise) through a separate channel. After the send loop exits, `<-recvErr` retrieves this reason. If the recv goroutine errored, we return that error. If it was EOF, we return nil (clean stream close).

**`stream.Context().Done()` select**: Prevents the recv goroutine from getting stuck trying to send to `ch` after the context is cancelled (e.g., client disconnected). The goroutine exits cleanly rather than leaking.

**Return `nil` on success**: This sends `grpc-status: 0` to the client, which causes the client's `Recv()` to return `io.EOF`. Returning any non-nil error sends a non-zero status.

## Alternative: simpler version (without context cancellation guard)

For the purpose of this challenge, a simpler version also passes:

```go
func (s *ChatServer) Chat(stream ChatService_ChatServer) error {
	ch := make(chan *ChatMessage, 16)
	errCh := make(chan error, 1)

	go func() {
		defer close(ch)
		for {
			msg, err := stream.Recv()
			if err == io.EOF {
				errCh <- nil
				return
			}
			if err != nil {
				errCh <- err
				return
			}
			ch <- msg
		}
	}()

	for msg := range ch {
		if err := stream.Send(msg); err != nil {
			return err
		}
	}
	return <-errCh
}
```

The difference: the simpler version doesn't check `stream.Context().Done()` in the send-to-channel step. In practice this is fine — if the context is cancelled, `stream.Send()` will return an error on the next iteration and the loop exits.

## The deadlock explained

```
Wrong (same goroutine):
  Recv() → returns msg1 (OK, client window has space)
  Send(msg1) → blocks (server→client window full because client is blocked sending)
  Client: Send(msg2) → blocks (client→server window full because server isn't reading)
  DEADLOCK: both sides blocked waiting for the other
  
Correct (two goroutines):
  Goroutine-recv: Recv() → returns msg1 → sends to chan (non-blocking if chan has space)
  Goroutine-recv: Recv() → returns msg2 → sends to chan (keeps draining client→server)
  Main/send loop: Send(msg1) → blocks briefly if window full → window drains as client reads
  Main/send loop: Send(msg2) → succeeds
  No deadlock: recv keeps draining regardless of send state
```
