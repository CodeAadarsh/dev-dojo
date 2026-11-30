# Bidirectional Streaming: Chat Echo

A Slack engineering post-mortem:

> *"The chat service deadlocked under load. Root cause: the bidi streaming handler called
> `stream.Send()` and `stream.Recv()` in the same goroutine, alternating. Under high throughput,
> the HTTP/2 flow control window filled up. Send() blocked waiting for the window to drain.
> Recv() was never called (we were blocked in Send()). The window never drained (the client
> was waiting for messages). Classic deadlock. Fix: separate goroutines for send and recv."*

Bidirectional streaming is the most powerful gRPC mode and the easiest to deadlock.
The fundamental rule: **never call `Send` and `Recv` in the same goroutine**.

---

## Background: Why Concurrent Send/Recv Is Required

The gRPC stream maps to a single HTTP/2 stream. That stream has two independent flow control
windows: one for client→server data, one for server→client data. If your handler alternates
`Recv() → Send() → Recv() → Send()`, the execution is:

```
Server side:
  Recv() ← blocked waiting for client message
  ...client sends message...
  Recv() returns
  Send() ← blocked if server→client window is full
  ...waiting for client to read (which it can't because it's sending)...
  DEADLOCK
```

The correct pattern:

```
Goroutine 1 (recv loop):     Goroutine 2 (send loop):
  for {                          for msg := range ch {
    msg, err := stream.Recv()      stream.Send(msg)
    if err == io.EOF { close(ch) }  }
    ch <- msg
  }
```

Recv and Send run independently. The HTTP/2 layer handles backpressure on each direction
separately. Neither goroutine blocks the other.

---

## Context

```
~/.kube-dojo-work/course-45/07-bidi-chat/
├── go.mod
├── chat.proto            ← ChatService with bidi Chat RPC
├── chat.pb.go            ← generated
├── chat_grpc.pb.go       ← generated: ChatService_ChatServer interface
├── server.go             ← YOUR FILE: implement Chat() with two goroutines
└── chat_test.go          ← visible smoke tests
```

```bash
bash courses/course-45-grpc-protobuf/challenges/07-bidi-chat/setup.sh
```

---

## The Generated Interface

```go
type ChatService_ChatServer interface {
    Send(*ChatMessage) error
    Recv() (*ChatMessage, error)
    grpc.ServerStream  // includes Context(), SendHeader(), SetTrailer(), etc.
}
```

No `context.Context` argument — use `stream.Context()` to check cancellation.

---

## Mission

Implement `Chat()` in `server.go` using two goroutines:

1. **Recv goroutine**: calls `stream.Recv()` in a loop. On `io.EOF`, close a channel. On other error, signal the send goroutine to stop.
2. **Send goroutine**: reads from the channel and calls `stream.Send()` for each message.

The handler returns `nil` after all messages are echoed and the client closes the send side.

---

## What `verify.sh` Checks

1. **Basic echo**: 2 messages sent → 2 messages received with same `id` and `text`
2. **Many messages**: 20 messages in sequence, all echoed
3. **Id and text preserved**: exact field values match across all 3 messages
4. **Concurrent clients**: 2 clients streaming simultaneously, each gets their own echoes (no cross-contamination)
5. **Clean shutdown**: after `CloseSend()`, the server returns `nil` → client sees `io.EOF` (not an error)

```bash
bash courses/course-45-grpc-protobuf/challenges/07-bidi-chat/verify.sh
```

---

## Why Deadlock in Same-Goroutine Approach

The simplest (wrong) implementation:

```go
// WRONG — deadlocks under load
func (s *ChatServer) Chat(stream ChatService_ChatServer) error {
    for {
        msg, err := stream.Recv()
        if err == io.EOF {
            return nil
        }
        if err != nil {
            return err
        }
        if err := stream.Send(msg); err != nil {  // ← blocks here if window full
            return err
        }
    }
}
```

This fails `TestChat_concurrent_clients` because two concurrent handlers each block in `Send()`,
filling the server→client windows of both streams. The clients are also blocked in `Send()` to
the server. Neither side can drain the other. The test times out.

The fix: goroutines. The recv goroutine keeps draining the client→server direction regardless
of what the send goroutine is doing.

---

## The Lifecycle Diagram

```
Client                                Server handler
  |                                   |  goroutine recv ←→ goroutine send
  |--Send(msg1)---------------------->|  recv: Recv() returns msg1, sends to chan
  |--Send(msg2)---------------------->|  send: Send(msg1)
  |                                   |  recv: Recv() returns msg2, sends to chan
  |<--ChatMessage(msg1 echo)----------|  send: Send(msg2)
  |<--ChatMessage(msg2 echo)----------|
  |--CloseSend()----------------------|  recv: Recv() returns io.EOF, closes chan
  |                                   |  send: chan drained, goroutine exits
  |                                   |  handler: return nil
  |<--grpc-status: 0 trailers---------|
  | Recv() → io.EOF                   |
```

The key insight: `CloseSend()` from the client sets EOF on the client→server direction of the
HTTP/2 stream. The server's `Recv()` returns `io.EOF`. The server→client direction is still open
until the handler returns.
