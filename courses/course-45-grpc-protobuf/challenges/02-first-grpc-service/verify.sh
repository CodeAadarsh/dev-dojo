#!/usr/bin/env bash
# Verifier for "First gRPC Service: Unary Echo".
# Ships a hidden test file, runs go test ./..., prints flag on full pass.
set -uo pipefail

SLUG="02-first-grpc-service"
WORK="$HOME/.kube-dojo-work/course-45/$SLUG"
FLAG='KUBE{unary_rpc_request_reply}'

fail() { echo "FAIL: $1"; exit 1; }

command -v go &>/dev/null || fail "go toolchain not found — install Go 1.21+"
[ -d "$WORK" ] || fail "work directory missing — run setup.sh first"
[ -f "$WORK/go.mod" ] || fail "go.mod missing — run setup.sh first"
[ -f "$WORK/server.go" ] || fail "server.go missing — run setup.sh first"
[ -f "$WORK/echo_grpc.pb.go" ] || fail "echo_grpc.pb.go missing — re-run setup.sh to regenerate stubs"

# ── hidden test file ──────────────────────────────────────────────────────────
cat > "$WORK/server_hidden_test.go" << 'GOEOF'
package echo02_test

import (
	"context"
	"strings"
	"testing"

	echo02 "dojo/echo02"

	"google.golang.org/grpc/codes"
	"google.golang.org/grpc/status"
)

func TestEcho_roundtrip(t *testing.T) {
	client := newConn(t)
	for _, msg := range []string{"hello", "world", "kubernetes", "gRPC rocks"} {
		resp, err := client.Echo(context.Background(), &echo02.EchoRequest{Message: msg})
		if err != nil {
			t.Fatalf("Echo(%q): %v", msg, err)
		}
		if resp.Message != msg {
			t.Fatalf("Echo(%q): want %q, got %q", msg, msg, resp.Message)
		}
	}
}

func TestEcho_empty_message_is_invalid_argument(t *testing.T) {
	client := newConn(t)
	_, err := client.Echo(context.Background(), &echo02.EchoRequest{Message: ""})
	if err == nil {
		t.Fatal("want error for empty message, got nil")
	}
	if status.Code(err) != codes.InvalidArgument {
		t.Fatalf("want INVALID_ARGUMENT, got %v", status.Code(err))
	}
}

func TestEcho_response_matches_request_exactly(t *testing.T) {
	client := newConn(t)
	msg := "  spaces and\ttabs\n"
	resp, err := client.Echo(context.Background(), &echo02.EchoRequest{Message: msg})
	if err != nil {
		t.Fatalf("Echo: %v", err)
	}
	if resp.Message != msg {
		t.Fatalf("response must match request exactly, want %q got %q", msg, resp.Message)
	}
}

func TestEcho_unicode(t *testing.T) {
	client := newConn(t)
	msg := "日本語テスト 🚀"
	resp, err := client.Echo(context.Background(), &echo02.EchoRequest{Message: msg})
	if err != nil {
		t.Fatalf("Echo unicode: %v", err)
	}
	if resp.Message != msg {
		t.Fatalf("unicode roundtrip failed: want %q got %q", msg, resp.Message)
	}
}

func TestEcho_large_message(t *testing.T) {
	client := newConn(t)
	msg := strings.Repeat("x", 1024*64) // 64 KiB
	resp, err := client.Echo(context.Background(), &echo02.EchoRequest{Message: msg})
	if err != nil {
		t.Fatalf("Echo large: %v", err)
	}
	if len(resp.Message) != len(msg) {
		t.Fatalf("large message: want len=%d, got len=%d", len(msg), len(resp.Message))
	}
}
GOEOF

cd "$WORK"
echo "Running go test ./... (visible + hidden tests)..."
echo ""
if go test ./... 2>&1; then
	echo ""
	echo "All tests passed. Submit this flag in the platform:"
	echo ""
	echo "    $FLAG"
else
	fail "test suite has failures — fix your implementation in server.go and retry"
fi
