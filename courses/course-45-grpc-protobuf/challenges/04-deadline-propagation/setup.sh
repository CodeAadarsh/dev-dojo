#!/usr/bin/env bash
# Plants the "Deadline Propagation" challenge — a 3-hop gRPC call chain.
# Service A calls B, B calls C. All must propagate the caller's deadline.
# Idempotent. Requires: go 1.21+
set -euo pipefail

SLUG="04-deadline-propagation"
BASE="$HOME/.kube-dojo-work/course-45"
WORK="$BASE/$SLUG"
mkdir -p "$WORK"

cat > "$WORK/go.mod" << 'EOF'
module dojo/deadline04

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

# A single proto with three services: A, B, C (each has a Process RPC)
cat > "$WORK/pipeline.proto" << 'EOF'
syntax = "proto3";
package pipeline.v1;
option go_package = "dojo/deadline04;deadline04";

// ServiceA is the entry point. Clients call A, which calls B, which calls C.
service ServiceA {
  rpc Process(ProcessRequest) returns (ProcessResponse);
}

// ServiceB is an intermediate hop.
service ServiceB {
  rpc Process(ProcessRequest) returns (ProcessResponse);
}

// ServiceC is the leaf. In tests, it can be made artificially slow.
service ServiceC {
  rpc Process(ProcessRequest) returns (ProcessResponse);
}

message ProcessRequest {
  string payload = 1;
}

message ProcessResponse {
  string result = 1;
  // hop_path records the chain e.g. "A->B->C"
  string hop_path = 2;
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

# ── server_a.go ───────────────────────────────────────────────────────────────
cat > "$WORK/server_a.go" << 'EOF'
package deadline04

import (
	"context"
)

// ServerA implements ServiceAServer.
// It calls ServiceB to process the request.
type ServerA struct {
	UnimplementedServiceAServer
	// BClient is the gRPC client for ServiceB. Injected at construction.
	BClient ServiceBClient
}

// NewServerA creates a ServiceA that delegates to the provided ServiceB client.
func NewServerA(bClient ServiceBClient) *ServerA {
	return &ServerA{BClient: bClient}
}

// Process forwards the request to ServiceB and returns its response.
//
// IMPORTANT: Pass ctx directly to the downstream call — do NOT create a new
// context. The incoming ctx carries the caller's deadline via gRPC metadata.
// Creating context.WithTimeout(context.Background(), ...) would reset the
// deadline and prevent proper propagation.
func (s *ServerA) Process(ctx context.Context, req *ProcessRequest) (*ProcessResponse, error) {
	panic("implement me: call s.BClient.Process(ctx, req) and return the result")
}
EOF

# ── server_b.go ───────────────────────────────────────────────────────────────
cat > "$WORK/server_b.go" << 'EOF'
package deadline04

import (
	"context"
)

// ServerB implements ServiceBServer.
// It calls ServiceC to process the request.
type ServerB struct {
	UnimplementedServiceBServer
	// CClient is the gRPC client for ServiceC. Injected at construction.
	CClient ServiceCClient
}

// NewServerB creates a ServiceB that delegates to the provided ServiceC client.
func NewServerB(cClient ServiceCClient) *ServerB {
	return &ServerB{CClient: cClient}
}

// Process forwards the request to ServiceC and returns its response.
// Same deadline propagation rule as ServerA applies here.
func (s *ServerB) Process(ctx context.Context, req *ProcessRequest) (*ProcessResponse, error) {
	panic("implement me: call s.CClient.Process(ctx, req) and return the result")
}
EOF

# ── server_c.go (provided — this is the slow leaf) ────────────────────────────
cat > "$WORK/server_c.go" << 'EOF'
package deadline04

import (
	"context"
	"fmt"
	"time"
)

// ServerC implements ServiceCServer.
// It sleeps for SleepDuration before responding — used by tests to simulate slowness.
type ServerC struct {
	UnimplementedServiceCServer
	// SleepDuration is how long C sleeps before responding. Set in tests.
	SleepDuration time.Duration
}

// NewServerC creates a ServiceC leaf. Set SleepDuration to simulate slowness.
func NewServerC(sleep time.Duration) *ServerC {
	return &ServerC{SleepDuration: sleep}
}

// Process is the leaf handler. It sleeps (to simulate latency) and respects context cancellation.
func (s *ServerC) Process(ctx context.Context, req *ProcessRequest) (*ProcessResponse, error) {
	select {
	case <-time.After(s.SleepDuration):
		return &ProcessResponse{
			Result:  fmt.Sprintf("processed: %s", req.Payload),
			HopPath: "C",
		}, nil
	case <-ctx.Done():
		return nil, ctx.Err()
	}
}
EOF

# ── visible test ──────────────────────────────────────────────────────────────
cat > "$WORK/pipeline_test.go" << 'EOF'
package deadline04_test

import (
	"context"
	"net"
	"testing"
	"time"

	dl "dojo/deadline04"

	"google.golang.org/grpc"
	"google.golang.org/grpc/codes"
	"google.golang.org/grpc/credentials/insecure"
	"google.golang.org/grpc/status"
	"google.golang.org/grpc/test/bufconn"
)

func setupChain(t *testing.T, cSleep time.Duration) dl.ServiceAClient {
	t.Helper()

	// Start C
	lisC := bufconn.Listen(1 << 20)
	srvC := grpc.NewServer()
	dl.RegisterServiceCServer(srvC, dl.NewServerC(cSleep))
	go func() { _ = srvC.Serve(lisC) }()
	t.Cleanup(func() { srvC.Stop(); lisC.Close() })

	connC, err := grpc.NewClient("passthrough:///bufnet-c",
		grpc.WithContextDialer(func(ctx context.Context, _ string) (net.Conn, error) {
			return lisC.DialContext(ctx)
		}),
		grpc.WithTransportCredentials(insecure.NewCredentials()),
	)
	if err != nil {
		t.Fatalf("dial C: %v", err)
	}
	t.Cleanup(func() { connC.Close() })
	cClient := dl.NewServiceCClient(connC)

	// Start B (uses C)
	lisB := bufconn.Listen(1 << 20)
	srvB := grpc.NewServer()
	dl.RegisterServiceBServer(srvB, dl.NewServerB(cClient))
	go func() { _ = srvB.Serve(lisB) }()
	t.Cleanup(func() { srvB.Stop(); lisB.Close() })

	connB, err := grpc.NewClient("passthrough:///bufnet-b",
		grpc.WithContextDialer(func(ctx context.Context, _ string) (net.Conn, error) {
			return lisB.DialContext(ctx)
		}),
		grpc.WithTransportCredentials(insecure.NewCredentials()),
	)
	if err != nil {
		t.Fatalf("dial B: %v", err)
	}
	t.Cleanup(func() { connB.Close() })
	bClient := dl.NewServiceBClient(connB)

	// Start A (uses B)
	lisA := bufconn.Listen(1 << 20)
	srvA := grpc.NewServer()
	dl.RegisterServiceAServer(srvA, dl.NewServerA(bClient))
	go func() { _ = srvA.Serve(lisA) }()
	t.Cleanup(func() { srvA.Stop(); lisA.Close() })

	connA, err := grpc.NewClient("passthrough:///bufnet-a",
		grpc.WithContextDialer(func(ctx context.Context, _ string) (net.Conn, error) {
			return lisA.DialContext(ctx)
		}),
		grpc.WithTransportCredentials(insecure.NewCredentials()),
	)
	if err != nil {
		t.Fatalf("dial A: %v", err)
	}
	t.Cleanup(func() { connA.Close() })
	return dl.NewServiceAClient(connA)
}

func TestChain_happy_path(t *testing.T) {
	client := setupChain(t, 10*time.Millisecond)
	ctx, cancel := context.WithTimeout(context.Background(), 2*time.Second)
	defer cancel()
	resp, err := client.Process(ctx, &dl.ProcessRequest{Payload: "test"})
	if err != nil {
		t.Fatalf("Process: %v", err)
	}
	if resp == nil || resp.Result == "" {
		t.Fatal("want non-empty response")
	}
}

func TestChain_deadline_propagation(t *testing.T) {
	// C sleeps 500ms; client deadline is 200ms — DEADLINE_EXCEEDED must propagate
	client := setupChain(t, 500*time.Millisecond)
	ctx, cancel := context.WithTimeout(context.Background(), 200*time.Millisecond)
	defer cancel()
	_, err := client.Process(ctx, &dl.ProcessRequest{Payload: "slow"})
	if status.Code(err) != codes.DeadlineExceeded {
		t.Fatalf("want DEADLINE_EXCEEDED, got %v", err)
	}
}
EOF

echo ""
echo "Work directory : $WORK"
echo ""
echo "Task: implement Process() in server_a.go and server_b.go."
echo "      Pass ctx directly to downstream calls — never create a new context."
echo ""
echo "Run local tests : cd $WORK && go test ./..."
echo "Verify + flag   : bash courses/course-45-grpc-protobuf/challenges/04-deadline-propagation/verify.sh"
