#!/usr/bin/env bash
# Verifier for "gRPC-Gateway: REST Transcoding".
set -uo pipefail

SLUG="08-grpc-gateway-transcode"
WORK="$HOME/.kube-dojo-work/course-45/$SLUG"
FLAG='KUBE{grpc_gateway_bridges_rest_and_grpc}'

fail() { echo "FAIL: $1"; exit 1; }

command -v go &>/dev/null || fail "go toolchain not found — install Go 1.21+"
[ -d "$WORK" ] || fail "work directory missing — run setup.sh first"
[ -f "$WORK/gateway.go" ] || fail "gateway.go missing — run setup.sh first"
[ -f "$WORK/items_grpc.pb.go" ] || fail "items_grpc.pb.go missing — re-run setup.sh"

cat > "$WORK/gateway_hidden_test.go" << 'GOEOF'
package items08_test

import (
	"encoding/json"
	"fmt"
	"io"
	"net/http"
	"testing"

	items "dojo/items08"
)

func TestGateway_rest_parity_with_grpc(t *testing.T) {
	grpcAddr, httpAddr := setupServers(t)

	// Get via REST
	resp, err := http.Get(fmt.Sprintf("http://%s/v1/items/item-2", httpAddr))
	if err != nil {
		t.Fatalf("REST GET item-2: %v", err)
	}
	defer resp.Body.Close()
	if resp.StatusCode != 200 {
		body, _ := io.ReadAll(resp.Body)
		t.Fatalf("REST: want 200, got %d: %s", resp.StatusCode, body)
	}
	var restItem map[string]any
	if err := json.NewDecoder(resp.Body).Decode(&restItem); err != nil {
		t.Fatalf("decode REST: %v", err)
	}

	// Get via gRPC
	import_grpc_conn_helper(t, grpcAddr, func(client items.ItemServiceClient) {
		grpcItem, err := client.GetItem(importContext(t), &items.GetItemRequest{Id: "item-2"})
		if err != nil {
			t.Fatalf("gRPC GetItem: %v", err)
		}
		// REST id must match gRPC id
		if restItem["id"] != grpcItem.Id {
			t.Fatalf("parity: REST id=%v, gRPC id=%v", restItem["id"], grpcItem.Id)
		}
		// REST name must match gRPC name
		if restItem["name"] != grpcItem.Name {
			t.Fatalf("parity: REST name=%v, gRPC name=%v", restItem["name"], grpcItem.Name)
		}
	})
}

func TestGateway_not_found_returns_404(t *testing.T) {
	_, httpAddr := setupServers(t)
	resp, err := http.Get(fmt.Sprintf("http://%s/v1/items/nonexistent-id", httpAddr))
	if err != nil {
		t.Fatalf("GET nonexistent: %v", err)
	}
	defer resp.Body.Close()
	if resp.StatusCode != 404 {
		t.Fatalf("want 404 for not-found item, got %d", resp.StatusCode)
	}
}

func TestGateway_list_items_rest(t *testing.T) {
	_, httpAddr := setupServers(t)
	resp, err := http.Get(fmt.Sprintf("http://%s/v1/items", httpAddr))
	if err != nil {
		t.Fatalf("GET /v1/items: %v", err)
	}
	defer resp.Body.Close()
	if resp.StatusCode != 200 {
		body, _ := io.ReadAll(resp.Body)
		t.Fatalf("want 200, got %d: %s", resp.StatusCode, body)
	}
	var result map[string]any
	if err := json.NewDecoder(resp.Body).Decode(&result); err != nil {
		t.Fatalf("decode list: %v", err)
	}
	itemsArr, ok := result["items"].([]any)
	if !ok || len(itemsArr) == 0 {
		t.Fatalf("want non-empty items array, got %v", result)
	}
}
GOEOF

# Fix the hidden test — replace placeholder functions with real implementations
cat > "$WORK/testhelper_hidden_test.go" << 'GOEOF'
package items08_test

import (
	"context"
	"testing"

	items "dojo/items08"

	"google.golang.org/grpc"
	"google.golang.org/grpc/credentials/insecure"
)

func import_grpc_conn_helper(t *testing.T, grpcAddr string, fn func(items.ItemServiceClient)) {
	t.Helper()
	conn, err := grpc.NewClient(grpcAddr, grpc.WithTransportCredentials(insecure.NewCredentials()))
	if err != nil {
		t.Fatalf("dial: %v", err)
	}
	defer conn.Close()
	fn(items.NewItemServiceClient(conn))
}

func importContext(t *testing.T) context.Context {
	t.Helper()
	ctx, cancel := context.WithTimeout(context.Background(), 5000000000)
	t.Cleanup(cancel)
	return ctx
}
GOEOF

cd "$WORK"
echo "Running go test -timeout 30s ./... (visible + hidden tests)..."
echo ""
if go test -timeout 30s ./... 2>&1; then
	echo ""
	echo "All tests passed. Submit this flag in the platform:"
	echo ""
	echo "    $FLAG"
else
	fail "test suite has failures — fix StartGateway() in gateway.go and retry"
fi
