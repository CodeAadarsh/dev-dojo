#!/usr/bin/env bash
# Verifier for "Deadline Propagation Across Hops".
set -uo pipefail

SLUG="04-deadline-propagation"
WORK="$HOME/.kube-dojo-work/course-45/$SLUG"
FLAG='KUBE{deadlines_beat_timeouts}'

fail() { echo "FAIL: $1"; exit 1; }

command -v go &>/dev/null || fail "go toolchain not found — install Go 1.21+"
[ -d "$WORK" ] || fail "work directory missing — run setup.sh first"
[ -f "$WORK/server_a.go" ] || fail "server_a.go missing — run setup.sh first"
[ -f "$WORK/server_b.go" ] || fail "server_b.go missing — run setup.sh first"
[ -f "$WORK/pipeline_grpc.pb.go" ] || fail "pipeline_grpc.pb.go missing — re-run setup.sh"

cat > "$WORK/pipeline_hidden_test.go" << 'GOEOF'
package deadline04_test

import (
	"context"
	"runtime"
	"testing"
	"time"

	dl "dojo/deadline04"

	"google.golang.org/grpc/codes"
	"google.golang.org/grpc/status"
)

func TestChain_deadline_surfaces_as_deadline_exceeded(t *testing.T) {
	client := setupChain(t, 300*time.Millisecond)
	ctx, cancel := context.WithTimeout(context.Background(), 100*time.Millisecond)
	defer cancel()
	_, err := client.Process(ctx, &dl.ProcessRequest{Payload: "slow"})
	code := status.Code(err)
	if code != codes.DeadlineExceeded && code != codes.Canceled {
		t.Fatalf("want DEADLINE_EXCEEDED or CANCELED, got %v (code=%v)", err, code)
	}
}

func TestChain_no_goroutine_leak(t *testing.T) {
	before := runtime.NumGoroutine()
	client := setupChain(t, 200*time.Millisecond)
	for i := 0; i < 5; i++ {
		ctx, cancel := context.WithTimeout(context.Background(), 50*time.Millisecond)
		_, _ = client.Process(ctx, &dl.ProcessRequest{Payload: "leak-test"})
		cancel()
	}
	// Give goroutines a moment to settle
	time.Sleep(300 * time.Millisecond)
	after := runtime.NumGoroutine()
	// Allow some slack for gRPC internal goroutines
	if after > before+10 {
		t.Fatalf("goroutine leak: before=%d, after=%d", before, after)
	}
}

func TestChain_does_not_reset_deadline(t *testing.T) {
	// If A or B creates a NEW context.WithTimeout(context.Background(), ...) instead of
	// propagating ctx, then C would not see the deadline and would succeed.
	// This test verifies that the deadline is NOT reset.
	client := setupChain(t, 1*time.Second) // C is very slow
	ctx, cancel := context.WithTimeout(context.Background(), 100*time.Millisecond)
	defer cancel()

	start := time.Now()
	_, err := client.Process(ctx, &dl.ProcessRequest{Payload: "deadline-check"})
	elapsed := time.Since(start)

	if err == nil {
		t.Fatal("want error (C is 1s slow, deadline is 100ms), got nil — did you propagate the deadline?")
	}
	// Should fail fast (around 100ms), not after 1s (which would happen if deadline was reset)
	if elapsed > 500*time.Millisecond {
		t.Fatalf("call took %v — deadline was likely reset instead of propagated (should fail in ~100ms)", elapsed)
	}
}

func TestChain_happy_path_completes(t *testing.T) {
	client := setupChain(t, 10*time.Millisecond) // C is fast
	ctx, cancel := context.WithTimeout(context.Background(), 2*time.Second)
	defer cancel()
	resp, err := client.Process(ctx, &dl.ProcessRequest{Payload: "happy"})
	if err != nil {
		t.Fatalf("happy path: %v", err)
	}
	if resp.Result == "" {
		t.Fatal("want non-empty result")
	}
}
GOEOF

cd "$WORK"
echo "Running go test ./... (visible + hidden tests)..."
echo ""
if go test -timeout 30s ./... 2>&1; then
	echo ""
	echo "All tests passed. Submit this flag in the platform:"
	echo ""
	echo "    $FLAG"
else
	fail "test suite has failures — check deadline propagation in server_a.go and server_b.go"
fi
