#!/usr/bin/env bash
# Plants the "Interceptor Auth" challenge. Idempotent. Requires: go 1.21+
set -euo pipefail

SLUG="05-interceptor-auth"
BASE="$HOME/.kube-dojo-work/course-45"
WORK="$BASE/$SLUG"
mkdir -p "$WORK"

cat > "$WORK/go.mod" << 'EOF'
module dojo/authsvc05

go 1.21

require (
	google.golang.org/grpc v1.64.0
	google.golang.org/protobuf v1.34.1
)
EOF

cat > "$WORK/buf.yaml" << 'EOF'
version: v1
EOF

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

cat > "$WORK/greeter.proto" << 'EOF'
syntax = "proto3";
package greeter.v1;
option go_package = "dojo/authsvc05;authsvc05";

// GreeterService requires a valid bearer token in the "authorization" metadata key.
service GreeterService {
  // SayHello returns a greeting. Requires Authorization: Bearer <token>.
  rpc SayHello(HelloRequest) returns (HelloResponse);
}

message HelloRequest {
  string name = 1;
}

message HelloResponse {
  string greeting = 1;
}
EOF

export GOPATH="${GOPATH:-$HOME/go}"
export PATH="$GOPATH/bin:$PATH"

if ! command -v buf &>/dev/null; then
  echo "Installing buf..."
  go install github.com/bufbuild/buf/cmd/buf@v1.28.1
fi

echo "Generating protobuf stubs..."
(cd "$WORK" && buf generate) || {
  echo "ERROR: buf generate failed. Check internet access and re-run setup.sh."
  exit 1
}

echo "Running go mod tidy..."
(cd "$WORK" && go mod tidy)

# ── auth.go — interceptor stub ────────────────────────────────────────────────
cat > "$WORK/auth.go" << 'EOF'
package authsvc05

import (
	"context"

	"google.golang.org/grpc"
)

// ValidToken is the bearer token that grants access.
// Callers must send: Authorization: Bearer dojo-secret-token
const ValidToken = "dojo-secret-token"

// AuthInterceptor returns a UnaryServerInterceptor that enforces bearer token auth.
//
// Contract:
//   - Extract the "authorization" key from incoming gRPC metadata.
//   - If absent, return codes.Unauthenticated with message "missing authorization header".
//   - If present but not in format "Bearer <token>", return codes.Unauthenticated.
//   - If the token does not equal ValidToken, return codes.Unauthenticated.
//   - If valid, call handler(ctx, req) and return its result unchanged.
//
// Use metadata.FromIncomingContext(ctx) to extract metadata.
// The metadata key is lowercase "authorization" (gRPC lowercases all header names).
func AuthInterceptor() grpc.UnaryServerInterceptor {
	return func(ctx context.Context, req any, info *grpc.UnaryServerInfo, handler grpc.UnaryHandler) (any, error) {
		panic("implement me")
	}
}
EOF

# ── server.go — greeter implementation (provided) ─────────────────────────────
cat > "$WORK/server.go" << 'EOF'
package authsvc05

import (
	"context"
	"fmt"
)

// GreeterServer implements GreeterServiceServer.
type GreeterServer struct {
	UnimplementedGreeterServiceServer
}

// NewGreeterServer returns a ready-to-use GreeterServer.
func NewGreeterServer() *GreeterServer {
	return &GreeterServer{}
}

// SayHello returns a simple greeting.
func (s *GreeterServer) SayHello(ctx context.Context, req *HelloRequest) (*HelloResponse, error) {
	return &HelloResponse{Greeting: fmt.Sprintf("Hello, %s!", req.Name)}, nil
}
EOF

# ── visible test ──────────────────────────────────────────────────────────────
cat > "$WORK/auth_test.go" << 'EOF'
package authsvc05_test

import (
	"context"
	"net"
	"testing"

	auth "dojo/authsvc05"

	"google.golang.org/grpc"
	"google.golang.org/grpc/codes"
	"google.golang.org/grpc/credentials/insecure"
	"google.golang.org/grpc/metadata"
	"google.golang.org/grpc/status"
	"google.golang.org/grpc/test/bufconn"
)

func newConn(t *testing.T) auth.GreeterServiceClient {
	t.Helper()
	lis := bufconn.Listen(1 << 20)
	srv := grpc.NewServer(grpc.UnaryInterceptor(auth.AuthInterceptor()))
	auth.RegisterGreeterServiceServer(srv, auth.NewGreeterServer())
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
	return auth.NewGreeterServiceClient(conn)
}

func TestAuth_no_token(t *testing.T) {
	client := newConn(t)
	_, err := client.SayHello(context.Background(), &auth.HelloRequest{Name: "world"})
	if status.Code(err) != codes.Unauthenticated {
		t.Fatalf("want UNAUTHENTICATED for no token, got %v", err)
	}
}

func TestAuth_valid_token(t *testing.T) {
	client := newConn(t)
	ctx := metadata.AppendToOutgoingContext(context.Background(),
		"authorization", "Bearer "+auth.ValidToken)
	resp, err := client.SayHello(ctx, &auth.HelloRequest{Name: "world"})
	if err != nil {
		t.Fatalf("want success, got %v", err)
	}
	if resp.Greeting == "" {
		t.Fatal("want non-empty greeting")
	}
}
EOF

echo ""
echo "Work directory : $WORK"
echo ""
echo "Task: implement AuthInterceptor() in auth.go"
echo "      The interceptor must enforce 'Authorization: Bearer dojo-secret-token'"
echo ""
echo "Run local tests : cd $WORK && go test ./..."
echo "Verify + flag   : bash courses/course-45-grpc-protobuf/challenges/05-interceptor-auth/verify.sh"
