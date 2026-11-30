#!/usr/bin/env bash
# Verifier for "Server Streaming: Watch Feed".
set -uo pipefail

SLUG="03-server-streaming"
WORK="$HOME/.kube-dojo-work/course-45/$SLUG"
FLAG='KUBE{streams_flow_until_server_closes}'

fail() { echo "FAIL: $1"; exit 1; }

command -v go &>/dev/null || fail "go toolchain not found — install Go 1.21+"
[ -d "$WORK" ] || fail "work directory missing — run setup.sh first"
[ -f "$WORK/server.go" ] || fail "server.go missing — run setup.sh first"
[ -f "$WORK/watch_grpc.pb.go" ] || fail "watch_grpc.pb.go missing — re-run setup.sh"

cat > "$WORK/server_hidden_test.go" << 'GOEOF'
package watch03_test

import (
	"context"
	"fmt"
	"io"
	"testing"

	watch03 "dojo/watch03"

	"google.golang.org/grpc/codes"
	"google.golang.org/grpc/status"
)

func TestWatch_count_1(t *testing.T) {
	client := newConn(t)
	stream, err := client.Watch(context.Background(), &watch03.WatchRequest{Count: 1, Label: "solo"})
	if err != nil {
		t.Fatalf("Watch(1): %v", err)
	}
	evt, err := stream.Recv()
	if err != nil {
		t.Fatalf("Recv: %v", err)
	}
	if evt.Seq != 1 {
		t.Fatalf("want seq=1, got %d", evt.Seq)
	}
	if evt.Label != "solo" {
		t.Fatalf("want label='solo', got %q", evt.Label)
	}
	if evt.Payload != "event-1" {
		t.Fatalf("want payload='event-1', got %q", evt.Payload)
	}
	if _, err := stream.Recv(); err != io.EOF {
		t.Fatalf("want io.EOF after count=1, got %v", err)
	}
}

func TestWatch_sequence_ordering(t *testing.T) {
	client := newConn(t)
	const n = 50
	stream, err := client.Watch(context.Background(), &watch03.WatchRequest{Count: n, Label: "order"})
	if err != nil {
		t.Fatalf("Watch(%d): %v", n, err)
	}
	for i := int32(1); i <= n; i++ {
		evt, err := stream.Recv()
		if err != nil {
			t.Fatalf("Recv event %d: %v", i, err)
		}
		if evt.Seq != i {
			t.Fatalf("ordering: want seq=%d, got seq=%d", i, evt.Seq)
		}
		want := fmt.Sprintf("event-%d", i)
		if evt.Payload != want {
			t.Fatalf("seq=%d: want payload=%q, got %q", i, want, evt.Payload)
		}
	}
	if _, err := stream.Recv(); err != io.EOF {
		t.Fatalf("want io.EOF after all events, got %v", err)
	}
}

func TestWatch_label_propagation(t *testing.T) {
	client := newConn(t)
	const lbl = "myservice-prod"
	stream, err := client.Watch(context.Background(), &watch03.WatchRequest{Count: 5, Label: lbl})
	if err != nil {
		t.Fatalf("Watch: %v", err)
	}
	for i := 0; i < 5; i++ {
		evt, err := stream.Recv()
		if err != nil {
			t.Fatalf("Recv: %v", err)
		}
		if evt.Label != lbl {
			t.Fatalf("event %d: want label=%q, got %q", i+1, lbl, evt.Label)
		}
	}
}

func TestWatch_zero_count_invalid(t *testing.T) {
	client := newConn(t)
	stream, err := client.Watch(context.Background(), &watch03.WatchRequest{Count: 0, Label: "x"})
	if err == nil {
		_, err = stream.Recv()
	}
	if status.Code(err) != codes.InvalidArgument {
		t.Fatalf("want INVALID_ARGUMENT for count=0, got %v", err)
	}
}

func TestWatch_negative_count_invalid(t *testing.T) {
	client := newConn(t)
	stream, err := client.Watch(context.Background(), &watch03.WatchRequest{Count: -1, Label: "x"})
	if err == nil {
		_, err = stream.Recv()
	}
	if status.Code(err) != codes.InvalidArgument {
		t.Fatalf("want INVALID_ARGUMENT for count=-1, got %v", err)
	}
}

func TestWatch_over_limit_invalid(t *testing.T) {
	client := newConn(t)
	stream, err := client.Watch(context.Background(), &watch03.WatchRequest{Count: 1001, Label: "x"})
	if err == nil {
		_, err = stream.Recv()
	}
	if status.Code(err) != codes.InvalidArgument {
		t.Fatalf("want INVALID_ARGUMENT for count=1001, got %v", err)
	}
}

func TestWatch_exact_count(t *testing.T) {
	client := newConn(t)
	const n = 10
	stream, err := client.Watch(context.Background(), &watch03.WatchRequest{Count: n, Label: "exact"})
	if err != nil {
		t.Fatalf("Watch: %v", err)
	}
	got := 0
	for {
		_, err := stream.Recv()
		if err == io.EOF {
			break
		}
		if err != nil {
			t.Fatalf("Recv: %v", err)
		}
		got++
	}
	if got != n {
		t.Fatalf("want exactly %d events, got %d", n, got)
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
	fail "test suite has failures — fix Watch() in server.go and retry"
fi
