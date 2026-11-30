#!/usr/bin/env bash
# Plants the "gRPC-Gateway: REST Transcoding" challenge. Idempotent. Requires: go 1.21+
set -euo pipefail

SLUG="08-grpc-gateway-transcode"
BASE="$HOME/.kube-dojo-work/course-45"
WORK="$BASE/$SLUG"
mkdir -p "$WORK"

cat > "$WORK/go.mod" << 'EOF'
module dojo/items08

go 1.21

require (
	github.com/grpc-ecosystem/grpc-gateway/v2 v2.20.0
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
  - plugin: buf.build/grpc-ecosystem/gateway:v2.20.0
    out: .
    opt: paths=source_relative
EOF

# The proto WITH http annotations already filled in (learner needs to wire the gateway)
cat > "$WORK/items.proto" << 'EOF'
syntax = "proto3";
package items.v1;
option go_package = "dojo/items08;items08";

import "google/api/annotations.proto";

// ItemService manages catalog items.
service ItemService {
  // GetItem returns an item by ID.
  // REST: GET /v1/items/{id}
  rpc GetItem(GetItemRequest) returns (Item) {
    option (google.api.http) = {
      get: "/v1/items/{id}"
    };
  }

  // ListItems returns all items.
  // REST: GET /v1/items
  rpc ListItems(ListItemsRequest) returns (ListItemsResponse) {
    option (google.api.http) = {
      get: "/v1/items"
    };
  }
}

message Item {
  string id   = 1;
  string name = 2;
  int32  qty  = 3;
}

message GetItemRequest {
  string id = 1;
}

message ListItemsRequest {}

message ListItemsResponse {
  repeated Item items = 1;
}
EOF

export GOPATH="${GOPATH:-$HOME/go}"
export PATH="$GOPATH/bin:$PATH"

if ! command -v buf &>/dev/null; then
  echo "Installing buf..."
  go install github.com/bufbuild/buf/cmd/buf@v1.28.1
fi

echo "Generating protobuf + gateway stubs..."
(cd "$WORK" && buf generate) || {
  echo "ERROR: buf generate failed. Check internet access and re-run setup.sh."
  exit 1
}

echo "Running go mod tidy..."
(cd "$WORK" && go mod tidy)

# ── server.go — gRPC server implementation (provided) ─────────────────────────
cat > "$WORK/server.go" << 'EOF'
package items08

import (
	"context"
	"fmt"

	"google.golang.org/grpc/codes"
	"google.golang.org/grpc/status"
)

// ItemServer implements ItemServiceServer.
type ItemServer struct {
	UnimplementedItemServiceServer
	items map[string]*Item
}

// NewItemServer returns an ItemServer pre-populated with test data.
func NewItemServer() *ItemServer {
	return &ItemServer{
		items: map[string]*Item{
			"item-1": {Id: "item-1", Name: "Widget", Qty: 42},
			"item-2": {Id: "item-2", Name: "Gadget", Qty: 7},
			"item-3": {Id: "item-3", Name: "Doohickey", Qty: 100},
		},
	}
}

// GetItem returns an item by ID.
func (s *ItemServer) GetItem(ctx context.Context, req *GetItemRequest) (*Item, error) {
	item, ok := s.items[req.Id]
	if !ok {
		return nil, status.Errorf(codes.NotFound, "item %q not found", req.Id)
	}
	return item, nil
}

// ListItems returns all items.
func (s *ItemServer) ListItems(ctx context.Context, req *ListItemsRequest) (*ListItemsResponse, error) {
	var items []*Item
	for _, item := range s.items {
		items = append(items, item)
	}
	_ = fmt.Sprintf // keep import
	return &ListItemsResponse{Items: items}, nil
}
EOF

# ── gateway.go — the learner implements this ──────────────────────────────────
cat > "$WORK/gateway.go" << 'EOF'
package items08

import (
	"context"
	"net/http"
)

// StartGateway starts an HTTP/JSON → gRPC gateway that listens on httpAddr
// and proxies to the gRPC server at grpcAddr.
//
// Contract:
//   - Use runtime.NewServeMux() from "github.com/grpc-ecosystem/grpc-gateway/v2/runtime"
//   - Register the ItemService handler using RegisterItemServiceHandlerFromEndpoint
//   - Start the HTTP server on httpAddr (call http.ListenAndServe)
//   - Return any error from http.ListenAndServe (use a goroutine to serve, return via errCh)
//
// Example URL that must work after StartGateway:
//   GET http://localhost:8092/v1/items/item-1
//     → {"id":"item-1","name":"Widget","qty":42}
//
// Hint: RegisterItemServiceHandlerFromEndpoint signature:
//   func RegisterItemServiceHandlerFromEndpoint(
//       ctx context.Context,
//       mux *runtime.ServeMux,
//       endpoint string,
//       opts []grpc.DialOption,
//   ) error
func StartGateway(ctx context.Context, httpAddr, grpcAddr string) error {
	_ = http.ListenAndServe // keep import
	panic("implement me")
}
EOF

# ── visible integration test ──────────────────────────────────────────────────
cat > "$WORK/gateway_test.go" << 'EOF'
package items08_test

import (
	"context"
	"encoding/json"
	"fmt"
	"io"
	"net"
	"net/http"
	"testing"
	"time"

	items "dojo/items08"

	"google.golang.org/grpc"
	"google.golang.org/grpc/credentials/insecure"
)

func setupServers(t *testing.T) (grpcAddr, httpAddr string) {
	t.Helper()

	// Start gRPC server
	lisGRPC, err := net.Listen("tcp", "127.0.0.1:0")
	if err != nil {
		t.Fatalf("listen gRPC: %v", err)
	}
	grpcAddr = lisGRPC.Addr().String()
	srv := grpc.NewServer()
	items.RegisterItemServiceServer(srv, items.NewItemServer())
	go func() { _ = srv.Serve(lisGRPC) }()
	t.Cleanup(func() { srv.Stop() })

	// Start HTTP gateway
	lisHTTP, err := net.Listen("tcp", "127.0.0.1:0")
	if err != nil {
		t.Fatalf("listen HTTP: %v", err)
	}
	httpAddr = lisHTTP.Addr().String()
	lisHTTP.Close() // gateway will re-bind via http.ListenAndServe

	ctx, cancel := context.WithCancel(context.Background())
	t.Cleanup(cancel)
	go func() {
		_ = items.StartGateway(ctx, httpAddr, grpcAddr)
	}()

	// Wait for gateway to be ready
	deadline := time.Now().Add(5 * time.Second)
	for time.Now().Before(deadline) {
		resp, err := http.Get(fmt.Sprintf("http://%s/v1/items/item-1", httpAddr))
		if err == nil {
			resp.Body.Close()
			return grpcAddr, httpAddr
		}
		time.Sleep(50 * time.Millisecond)
	}
	t.Fatal("gateway did not start within 5 seconds")
	return
}

func TestGateway_GetItem_rest(t *testing.T) {
	_, httpAddr := setupServers(t)
	resp, err := http.Get(fmt.Sprintf("http://%s/v1/items/item-1", httpAddr))
	if err != nil {
		t.Fatalf("GET /v1/items/item-1: %v", err)
	}
	defer resp.Body.Close()
	if resp.StatusCode != 200 {
		body, _ := io.ReadAll(resp.Body)
		t.Fatalf("want 200, got %d: %s", resp.StatusCode, body)
	}
	var item map[string]any
	if err := json.NewDecoder(resp.Body).Decode(&item); err != nil {
		t.Fatalf("decode response: %v", err)
	}
	if item["id"] != "item-1" {
		t.Fatalf("want id=item-1, got %v", item["id"])
	}
}

func TestGateway_GetItem_grpc(t *testing.T) {
	grpcAddr, _ := setupServers(t)
	conn, err := grpc.NewClient(grpcAddr,
		grpc.WithTransportCredentials(insecure.NewCredentials()))
	if err != nil {
		t.Fatalf("dial gRPC: %v", err)
	}
	defer conn.Close()
	client := items.NewItemServiceClient(conn)
	item, err := client.GetItem(context.Background(), &items.GetItemRequest{Id: "item-1"})
	if err != nil {
		t.Fatalf("GetItem gRPC: %v", err)
	}
	if item.Id != "item-1" {
		t.Fatalf("want id=item-1, got %v", item.Id)
	}
}
EOF

echo ""
echo "Work directory : $WORK"
echo ""
echo "Generated files:"
echo "  items.pb.go       — message types"
echo "  items_grpc.pb.go  — service interface"
echo "  items.pb.gw.go    — gateway registration function (RegisterItemServiceHandlerFromEndpoint)"
echo ""
echo "Task: implement StartGateway() in gateway.go"
echo "      Wire runtime.NewServeMux() and RegisterItemServiceHandlerFromEndpoint()"
echo ""
echo "Run local tests : cd $WORK && go test ./..."
echo "Verify + flag   : bash courses/course-45-grpc-protobuf/challenges/08-grpc-gateway-transcode/verify.sh"
