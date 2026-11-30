#!/usr/bin/env bash
# Plants the "First gRPC Service" starter module. Idempotent.
# Requires: go 1.21+ (for buf install via go install)
set -euo pipefail

SLUG="02-first-grpc-service"
BASE="$HOME/.kube-dojo-work/course-45"
WORK="$BASE/$SLUG"
mkdir -p "$WORK"

# ── go.mod ────────────────────────────────────────────────────────────────────
cat > "$WORK/go.mod" << 'EOF'
module dojo/echo02

go 1.21

require (
	google.golang.org/grpc v1.64.0
	google.golang.org/protobuf v1.34.1
)
EOF

# ── buf.yaml ──────────────────────────────────────────────────────────────────
cat > "$WORK/buf.yaml" << 'EOF'
version: v1
EOF

# ── buf.gen.yaml ──────────────────────────────────────────────────────────────
cat > "$WORK/buf.gen.yaml" << 'EOF'
version: v1
plugins:
  - plugin: buf.build/protocolbuffers/go:v1.33.0
    out: .
    opt: paths=source_relative
  - plugin: buf.build/grpc/go:v1.3.0
    out: .
    opt: paths=source_relative,require_unimplemented_servers=true
EOF

# ── echo.proto ────────────────────────────────────────────────────────────────
cat > "$WORK/echo.proto" << 'EOF'
syntax = "proto3";
package echo.v1;
option go_package = "dojo/echo02;echo02";

// EchoService echoes messages back to the caller.
service EchoService {
  // Echo returns the request message unchanged.
  // Returns INVALID_ARGUMENT if the message field is empty.
  rpc Echo(EchoRequest) returns (EchoResponse);
}

message EchoRequest {
  string message = 1;
}

message EchoResponse {
  string message = 1;
}
EOF

# ── Ensure buf is installed ───────────────────────────────────────────────────
export GOPATH="${GOPATH:-$HOME/go}"
export PATH="$GOPATH/bin:$PATH"

if ! command -v buf &>/dev/null; then
  echo "Installing buf (this may take a moment)..."
  go install github.com/bufbuild/buf/cmd/buf@v1.28.1
fi

# ── Generate protobuf stubs ───────────────────────────────────────────────────
echo "Generating protobuf stubs via buf..."
(cd "$WORK" && buf generate) || {
  echo ""
  echo "ERROR: buf generate failed. Common causes:"
  echo "  - No internet access (buf.build remote plugins require network)"
  echo "  - buf not in PATH (re-open terminal after go install)"
  echo ""
  echo "To retry: cd $WORK && buf generate"
  exit 1
}

# ── go mod tidy ───────────────────────────────────────────────────────────────
echo "Running go mod tidy..."
(cd "$WORK" && go mod tidy)

# ── server.go (stub — the learner implements this) ────────────────────────────
cat > "$WORK/server.go" << 'EOF'
package echo02

import (
	"context"
)

// Server implements EchoServiceServer.
// Embed UnimplementedEchoServiceServer for forward compatibility with new methods.
type Server struct {
	UnimplementedEchoServiceServer
}

// NewServer returns a ready-to-use Server.
func NewServer() *Server {
	return &Server{}
}

// Echo echoes the request message back unchanged.
//
// Contract:
//   - Return the message field of the request in the response's message field.
//   - Return codes.InvalidArgument if req.Message is empty.
//   - Do not modify the message in any other way.
func (s *Server) Echo(ctx context.Context, req *EchoRequest) (*EchoResponse, error) {
	panic("implement me")
}
EOF

# ── server_test.go (visible smoke tests) ─────────────────────────────────────
cat > "$WORK/server_test.go" << 'EOF'
package echo02_test

import (
	"context"
	"net"
	"testing"

	echo02 "dojo/echo02"

	"google.golang.org/grpc"
	"google.golang.org/grpc/codes"
	"google.golang.org/grpc/credentials/insecure"
	"google.golang.org/grpc/status"
	"google.golang.org/grpc/test/bufconn"
)

const bufSize = 1 << 20 // 1 MiB

func newConn(t *testing.T) echo02.EchoServiceClient {
	t.Helper()
	lis := bufconn.Listen(bufSize)
	srv := grpc.NewServer()
	echo02.RegisterEchoServiceServer(srv, echo02.NewServer())
	go func() { _ = srv.Serve(lis) }()
	t.Cleanup(func() { srv.Stop(); lis.Close() })

	conn, err := grpc.NewClient("passthrough:///bufnet",
		grpc.WithContextDialer(func(ctx context.Context, _ string) (net.Conn, error) {
			return lis.DialContext(ctx)
		}),
		grpc.WithTransportCredentials(insecure.NewCredentials()),
	)
	if err != nil {
		t.Fatalf("dial: %v", err)
	}
	t.Cleanup(func() { conn.Close() })
	return echo02.NewEchoServiceClient(conn)
}

func TestEcho_basic(t *testing.T) {
	client := newConn(t)
	resp, err := client.Echo(context.Background(), &echo02.EchoRequest{Message: "hello"})
	if err != nil {
		t.Fatalf("Echo: %v", err)
	}
	if resp.Message != "hello" {
		t.Fatalf("want 'hello', got %q", resp.Message)
	}
}

func TestEcho_empty(t *testing.T) {
	client := newConn(t)
	_, err := client.Echo(context.Background(), &echo02.EchoRequest{Message: ""})
	if status.Code(err) != codes.InvalidArgument {
		t.Fatalf("want INVALID_ARGUMENT for empty message, got %v", err)
	}
}
EOF

echo ""
echo "Work directory : $WORK"
echo ""
echo "Generated files:"
echo "  echo.pb.go       — message types (EchoRequest, EchoResponse)"
echo "  echo_grpc.pb.go  — service interface + client (EchoServiceServer, RegisterEchoServiceServer)"
echo ""
echo "Your task: implement Echo() in server.go so all tests pass."
echo ""
echo "Run local tests : cd $WORK && go test ./..."
echo "Verify + flag   : bash courses/course-45-grpc-protobuf/challenges/02-first-grpc-service/verify.sh"
