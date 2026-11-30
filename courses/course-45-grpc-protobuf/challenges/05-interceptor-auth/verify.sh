#!/usr/bin/env bash
# Verifier for "Unary Interceptor: Bearer Token Auth".
set -uo pipefail

SLUG="05-interceptor-auth"
WORK="$HOME/.kube-dojo-work/course-45/$SLUG"
FLAG='KUBE{interceptors_are_grpc_middleware}'

fail() { echo "FAIL: $1"; exit 1; }

command -v go &>/dev/null || fail "go toolchain not found — install Go 1.21+"
[ -d "$WORK" ] || fail "work directory missing — run setup.sh first"
[ -f "$WORK/auth.go" ] || fail "auth.go missing — run setup.sh first"
[ -f "$WORK/greeter_grpc.pb.go" ] || fail "greeter_grpc.pb.go missing — re-run setup.sh"

cat > "$WORK/auth_hidden_test.go" << 'GOEOF'
package authsvc05_test

import (
	"context"
	"testing"

	auth "dojo/authsvc05"

	"google.golang.org/grpc/codes"
	"google.golang.org/grpc/metadata"
	"google.golang.org/grpc/status"
)

func TestAuth_wrong_token(t *testing.T) {
	client := newConn(t)
	ctx := metadata.AppendToOutgoingContext(context.Background(),
		"authorization", "Bearer wrong-token")
	_, err := client.SayHello(ctx, &auth.HelloRequest{Name: "x"})
	if status.Code(err) != codes.Unauthenticated {
		t.Fatalf("want UNAUTHENTICATED for wrong token, got %v", err)
	}
}

func TestAuth_missing_bearer_prefix(t *testing.T) {
	client := newConn(t)
	ctx := metadata.AppendToOutgoingContext(context.Background(),
		"authorization", auth.ValidToken) // no "Bearer " prefix
	_, err := client.SayHello(ctx, &auth.HelloRequest{Name: "x"})
	if status.Code(err) != codes.Unauthenticated {
		t.Fatalf("want UNAUTHENTICATED for missing Bearer prefix, got %v", err)
	}
}

func TestAuth_empty_authorization_header(t *testing.T) {
	client := newConn(t)
	ctx := metadata.AppendToOutgoingContext(context.Background(),
		"authorization", "")
	_, err := client.SayHello(ctx, &auth.HelloRequest{Name: "x"})
	if status.Code(err) != codes.Unauthenticated {
		t.Fatalf("want UNAUTHENTICATED for empty auth header, got %v", err)
	}
}

func TestAuth_valid_returns_correct_greeting(t *testing.T) {
	client := newConn(t)
	ctx := metadata.AppendToOutgoingContext(context.Background(),
		"authorization", "Bearer "+auth.ValidToken)
	resp, err := client.SayHello(ctx, &auth.HelloRequest{Name: "Alice"})
	if err != nil {
		t.Fatalf("valid token: unexpected error %v", err)
	}
	if resp.Greeting == "" {
		t.Fatal("want non-empty greeting")
	}
}

func TestAuth_interceptor_does_not_modify_response(t *testing.T) {
	client := newConn(t)
	ctx := metadata.AppendToOutgoingContext(context.Background(),
		"authorization", "Bearer "+auth.ValidToken)
	resp, err := client.SayHello(ctx, &auth.HelloRequest{Name: "Bob"})
	if err != nil {
		t.Fatalf("unexpected error: %v", err)
	}
	// Interceptor must not modify the response from the handler
	want := "Hello, Bob!"
	if resp.Greeting != want {
		t.Fatalf("want greeting %q, got %q", want, resp.Greeting)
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
	fail "test suite has failures — fix AuthInterceptor() in auth.go and retry"
fi
