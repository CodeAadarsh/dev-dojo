# Solution: First gRPC Service — Unary Echo

## The Implementation

```go
// server.go
package echo02

import (
	"context"

	"google.golang.org/grpc/codes"
	"google.golang.org/grpc/status"
)

type Server struct {
	UnimplementedEchoServiceServer
}

func NewServer() *Server {
	return &Server{}
}

func (s *Server) Echo(ctx context.Context, req *EchoRequest) (*EchoResponse, error) {
	if req.Message == "" {
		return nil, status.Error(codes.InvalidArgument, "message must not be empty")
	}
	return &EchoResponse{Message: req.Message}, nil
}
```

## Why each piece is correct

**`UnimplementedEchoServiceServer` embedding**: Required since protoc-gen-go-grpc generates the server interface with `mustEmbedUnimplementedEchoServiceServer()` as a private method. Only types that embed `UnimplementedEchoServiceServer` satisfy this. It also gives future-proofing: if a new method is added to the proto, your server won't break at compile time — it falls back to the unimplemented handler which returns `UNIMPLEMENTED`.

**`codes.InvalidArgument`**: The correct code for input validation failures. Clients can retry with different input. `INTERNAL` would be wrong (implies a server bug, not a caller mistake). Using `status.Error()` from the `google.golang.org/grpc/status` package creates a gRPC status error that serializes to `grpc-status: 3` in the response trailer.

**`return &EchoResponse{Message: req.Message}`**: Protobuf strings are UTF-8. The `Message` field copies the Go string by value. No allocation issues; the response is serialized to protobuf bytes by gRPC before the function returns.

## Running the verifier

```bash
bash courses/course-45-grpc-protobuf/challenges/02-first-grpc-service/verify.sh
```

## What the hidden tests check

- `Echo("")` → `INVALID_ARGUMENT` (not `nil` error, not `INTERNAL`)
- `Echo("  spaces\ttabs\n")` → response equals input exactly
- `Echo("日本語テスト 🚀")` → multi-byte UTF-8 roundtrip
- `Echo(64 KiB string)` → no truncation, correct length

## The gRPC server wiring (not needed for the challenge, useful context)

If you wanted to run this as a standalone server:
```go
package main

import (
	"log"
	"net"

	echo02 "dojo/echo02"
	"google.golang.org/grpc"
)

func main() {
	lis, err := net.Listen("tcp", ":9090")
	if err != nil {
		log.Fatal(err)
	}
	srv := grpc.NewServer()
	echo02.RegisterEchoServiceServer(srv, echo02.NewServer())
	log.Fatal(srv.Serve(lis))
}
```

Test it with grpcurl:
```bash
grpcurl -plaintext -d '{"message": "hello"}' localhost:9090 echo.v1.EchoService/Echo
```
