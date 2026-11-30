#!/usr/bin/env bash
# Verifier for "Bidirectional Streaming: Chat Echo".
set -uo pipefail

SLUG="07-bidi-chat"
WORK="$HOME/.kube-dojo-work/course-45/$SLUG"
FLAG='KUBE{bidi_streaming_needs_concurrent_io}'

fail() { echo "FAIL: $1"; exit 1; }

command -v go &>/dev/null || fail "go toolchain not found — install Go 1.21+"
[ -d "$WORK" ] || fail "work directory missing — run setup.sh first"
[ -f "$WORK/server.go" ] || fail "server.go missing — run setup.sh first"
[ -f "$WORK/chat_grpc.pb.go" ] || fail "chat_grpc.pb.go missing — re-run setup.sh"

cat > "$WORK/chat_hidden_test.go" << 'GOEOF'
package chat07_test

import (
	"context"
	"fmt"
	"io"
	"sync"
	"testing"
	"time"

	chat "dojo/chat07"
)

func TestChat_many_messages(t *testing.T) {
	client := newConn(t)
	stream, err := client.Chat(context.Background())
	if err != nil {
		t.Fatalf("Chat: %v", err)
	}

	const n = 20
	for i := 0; i < n; i++ {
		if err := stream.Send(&chat.ChatMessage{
			Id:   fmt.Sprintf("%d", i),
			Text: fmt.Sprintf("message-%d", i),
		}); err != nil {
			t.Fatalf("Send %d: %v", i, err)
		}
	}
	stream.CloseSend()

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
		t.Fatalf("want %d echoes, got %d", n, got)
	}
}

func TestChat_id_and_text_preserved(t *testing.T) {
	client := newConn(t)
	stream, err := client.Chat(context.Background())
	if err != nil {
		t.Fatalf("Chat: %v", err)
	}

	sent := []*chat.ChatMessage{
		{Id: "uuid-1", Text: "Hello, gRPC!"},
		{Id: "uuid-2", Text: "Bidirectional streaming"},
		{Id: "uuid-3", Text: "concurrent io"},
	}
	for _, m := range sent {
		if err := stream.Send(m); err != nil {
			t.Fatalf("Send: %v", err)
		}
	}
	stream.CloseSend()

	received := make(map[string]string)
	for {
		m, err := stream.Recv()
		if err == io.EOF {
			break
		}
		if err != nil {
			t.Fatalf("Recv: %v", err)
		}
		received[m.Id] = m.Text
	}

	for _, want := range sent {
		if got := received[want.Id]; got != want.Text {
			t.Fatalf("id=%s: want text=%q, got %q", want.Id, want.Text, got)
		}
	}
}

func TestChat_concurrent_clients(t *testing.T) {
	// Two clients send concurrently — server must handle both independently
	var wg sync.WaitGroup
	for c := 0; c < 2; c++ {
		wg.Add(1)
		go func(cid int) {
			defer wg.Done()
			client := newConn(t)
			stream, err := client.Chat(context.Background())
			if err != nil {
				t.Errorf("client %d Chat: %v", cid, err)
				return
			}
			for i := 0; i < 5; i++ {
				msg := &chat.ChatMessage{
					Id:   fmt.Sprintf("c%d-m%d", cid, i),
					Text: fmt.Sprintf("client%d-msg%d", cid, i),
				}
				if err := stream.Send(msg); err != nil {
					t.Errorf("client %d Send: %v", cid, err)
					return
				}
			}
			stream.CloseSend()
			got := 0
			for {
				_, err := stream.Recv()
				if err == io.EOF {
					break
				}
				if err != nil {
					t.Errorf("client %d Recv: %v", cid, err)
					return
				}
				got++
			}
			if got != 5 {
				t.Errorf("client %d: want 5 echoes, got %d", cid, got)
			}
		}(c)
	}

	done := make(chan struct{})
	go func() { wg.Wait(); close(done) }()
	select {
	case <-done:
	case <-time.After(10 * time.Second):
		t.Fatal("concurrent clients test timed out — possible deadlock in Chat handler")
	}
}

func TestChat_clean_shutdown(t *testing.T) {
	// After CloseSend, server must return nil (not an error) so client sees io.EOF
	client := newConn(t)
	stream, err := client.Chat(context.Background())
	if err != nil {
		t.Fatalf("Chat: %v", err)
	}
	stream.Send(&chat.ChatMessage{Id: "x", Text: "shutdown-test"})
	stream.CloseSend()

	// Recv until EOF — if the server returns a non-nil error, Recv returns that error
	for {
		_, err := stream.Recv()
		if err == io.EOF {
			return // correct: clean shutdown
		}
		if err != nil {
			t.Fatalf("want io.EOF on clean shutdown, got %v", err)
		}
	}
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
	fail "test suite has failures — fix Chat() concurrency in server.go and retry"
fi
