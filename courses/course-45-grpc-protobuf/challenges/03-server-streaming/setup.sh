#!/usr/bin/env bash
# Plants the "Server Streaming: Watch Feed" starter. Idempotent.
# Requires: go 1.21+
set -euo pipefail

SLUG="03-server-streaming"
BASE="$HOME/.kube-dojo-work/course-45"
WORK="$BASE/$SLUG"
mkdir -p "$WORK"

cat > "$WORK/go.mod" << 'EOF'
module dojo/watch03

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

cat > "$WORK/watch.proto" << 'EOF'
syntax = "proto3";
package watch.v1;
option go_package = "dojo/watch03;watch03";

// WatchService streams ordered events to the client.
service WatchService {
  // Watch streams Count events, each with a sequential sequence number starting at 1.
  // The stream closes cleanly (nil return) after sending Count events.
  // Returns INVALID_ARGUMENT if Count <= 0 or Count > 1000.
  rpc Watch(WatchRequest) returns (stream WatchEvent);
}

message WatchRequest {
  // Number of events to emit. Must be in range [1, 1000].
  int32 count = 1;
  // Label is attached to every emitted event's label field.
  string label = 2;
}

message WatchEvent {
  // Sequential event number, starting at 1 for the first event.
  int32 seq = 1;
  // Label copied from the WatchRequest.
  string label = 2;
  // Payload is "event-{seq}" (e.g. "event-1", "event-2").
  string payload = 3;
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

cat > "$WORK/server.go" << 'EOF'
package watch03

import (
	"fmt"

	"google.golang.org/grpc/codes"
	"google.golang.org/grpc/status"
)

// Server implements WatchServiceServer.
type Server struct {
	UnimplementedWatchServiceServer
}

// NewServer returns a ready-to-use Server.
func NewServer() *Server {
	return &Server{}
}

// Watch streams WatchEvent messages to the client.
//
// Contract:
//   - Return INVALID_ARGUMENT if req.Count <= 0 or req.Count > 1000.
//   - Emit exactly req.Count events.
//   - Event seq numbers start at 1 and increment by 1 (1, 2, 3, ..., Count).
//   - Each event's Label field equals req.Label.
//   - Each event's Payload field equals fmt.Sprintf("event-%d", seq).
//   - Return nil after sending the last event (clean stream close).
//   - If stream.Send returns an error (client disconnected), return that error immediately.
func (s *Server) Watch(req *WatchRequest, stream WatchService_WatchServer) error {
	_ = fmt.Sprintf // keep import
	_ = status.Error(codes.OK, "")
	panic("implement me")
}
EOF

cat > "$WORK/server_test.go" << 'EOF'
package watch03_test

import (
	"context"
	"io"
	"net"
	"testing"

	watch03 "dojo/watch03"

	"google.golang.org/grpc"
	"google.golang.org/grpc/credentials/insecure"
	"google.golang.org/grpc/test/bufconn"
)

func newConn(t *testing.T) watch03.WatchServiceClient {
	t.Helper()
	lis := bufconn.Listen(1 << 20)
	srv := grpc.NewServer()
	watch03.RegisterWatchServiceServer(srv, watch03.NewServer())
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
	return watch03.NewWatchServiceClient(conn)
}

func TestWatch_basic(t *testing.T) {
	client := newConn(t)
	stream, err := client.Watch(context.Background(), &watch03.WatchRequest{Count: 3, Label: "test"})
	if err != nil {
		t.Fatalf("Watch: %v", err)
	}
	for i := int32(1); i <= 3; i++ {
		evt, err := stream.Recv()
		if err != nil {
			t.Fatalf("Recv event %d: %v", i, err)
		}
		if evt.Seq != i {
			t.Fatalf("event %d: want seq=%d, got seq=%d", i, i, evt.Seq)
		}
	}
	if _, err := stream.Recv(); err != io.EOF {
		t.Fatalf("want io.EOF after last event, got %v", err)
	}
}
EOF

echo ""
echo "Work directory : $WORK"
echo ""
echo "Task: implement Watch() in server.go"
echo ""
echo "Run local tests : cd $WORK && go test ./..."
echo "Verify + flag   : bash courses/course-45-grpc-protobuf/challenges/03-server-streaming/verify.sh"
