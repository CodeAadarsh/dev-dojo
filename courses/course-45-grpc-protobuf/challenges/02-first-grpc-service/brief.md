# First gRPC Service: Unary Echo

A new microservice scaffold lands in a PR review. The comment:

> *"This is using raw HTTP/JSON for inter-service calls. We're moving to gRPC across the board.
> Can you implement the EchoService from the attached proto? It's the simplest possible service —
> unary request/response — but I want to see that you understand the generated interface,
> how to embed UnimplementedEchoServiceServer, and how to return proper status codes."*

This is the first gRPC service you implement from scratch. Get the basics right: implement the
interface, return the right status codes, make the verifier's edge cases pass.

---

## Context

`setup.sh` plants a Go module in your work directory:

```
~/.kube-dojo-work/course-45/02-first-grpc-service/
├── go.mod
├── buf.yaml / buf.gen.yaml
├── echo.proto              ← the contract
├── echo.pb.go              ← generated: EchoRequest, EchoResponse
├── echo_grpc.pb.go         ← generated: EchoServiceServer interface, RegisterEchoServiceServer
├── server.go               ← YOUR FILE: implement Echo()
└── server_test.go          ← visible smoke tests
```

**Prerequisites:** Go 1.21+ and internet access (buf uses remote plugins on first run).

```bash
go version   # must be >= go1.21
bash courses/course-45-grpc-protobuf/challenges/02-first-grpc-service/setup.sh
```

---

## The Proto Contract

```proto
service EchoService {
  rpc Echo(EchoRequest) returns (EchoResponse);
}

message EchoRequest { string message = 1; }
message EchoResponse { string message = 1; }
```

---

## Mission

Implement `Echo()` in `server.go`:

| Condition | Required behavior |
|-----------|-------------------|
| `req.Message` is non-empty | Return `&EchoResponse{Message: req.Message}` |
| `req.Message` is empty (`""`) | Return `codes.InvalidArgument` error |
| Any other case | Preserve the message exactly (whitespace, unicode, all bytes) |

The generated `echo_grpc.pb.go` defines the interface:
```go
type EchoServiceServer interface {
    Echo(context.Context, *EchoRequest) (*EchoResponse, error)
    mustEmbedUnimplementedEchoServiceServer()
}
```

Your `Server` struct embeds `UnimplementedEchoServiceServer` (from the generated file) which
satisfies `mustEmbedUnimplementedEchoServiceServer()`. You only need to override `Echo`.

---

## What `verify.sh` Checks

1. **Roundtrip** — `Echo("hello")` → `"hello"`, same for `"world"`, `"kubernetes"`, `"gRPC rocks"`
2. **Empty message** — `Echo("")` returns `codes.InvalidArgument` (not nil error, not `INTERNAL`)
3. **Exact match** — whitespace, tabs, and newlines in the message are preserved verbatim
4. **Unicode** — multi-byte UTF-8 strings roundtrip correctly
5. **Large payload** — 64 KiB message roundtrips without truncation

```bash
bash courses/course-45-grpc-protobuf/challenges/02-first-grpc-service/verify.sh
```

---

## Why gRPC vs REST Here

A unary gRPC call maps to a single HTTP/2 stream: `POST /echo.v1.EchoService/Echo` with
a 5-byte length-prefixed protobuf body. The response is another frame on the same stream,
followed by a HEADERS frame containing the `grpc-status` trailer.

Compared to HTTP/1.1 REST:
- No JSON parsing overhead (protobuf encode/decode is ~5-10x faster)
- Strongly typed: the .proto is the contract; generated code enforces it at compile time
- Bidirectional: the same connection carries both directions simultaneously
- Status codes: 16 specific codes vs HTTP's overloaded 400/500 space

The status codes matter: `INVALID_ARGUMENT` (bad request from the client) is distinct from
`INTERNAL` (unexpected server error) is distinct from `NOT_FOUND`. Callers can program
against these codes without parsing error message strings.
