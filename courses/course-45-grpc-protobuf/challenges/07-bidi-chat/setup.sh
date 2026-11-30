#!/usr/bin/env bash
# Plants the "Bidi Chat Echo" challenge. Idempotent. Requires: go 1.21+
set -euo pipefail

SLUG="07-bidi-chat"
BASE="$HOME/.kube-dojo-work/course-45"
WORK="$BASE/$SLUG"
mkdir -p "$WORK"

cat > "$WORK/go.mod" << 'EOF'
module dojo/chat07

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

cat > "$WORK/chat.proto" << 'EOF'
syntax = "proto3";
package chat.v1;
option go_package = "dojo/chat07;chat07";

// ChatService provides a bidirectional streaming chat.
service ChatService {
  // Chat streams messages from the client and echoes each one back.
  // The server echoes each received message unchanged.
  // When the client calls CloseSend(), the server must drain remaining
  // messages, send their echoes, and then close the stream cleanly (return nil).
  rpc Chat(stream ChatMessage) returns (stream ChatMessage);
}

message ChatMessage {
  // id is a client-assigned message ID for correlation.
  string id = 1;
  // text is the message content.
  string text = 2;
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

# ── server.go (stub) ──────────────────────────────────────────────────────────
cat > "$WORK/server.go" << 'EOF'
package chat07

import (
	"io"
)

// ChatServer implements ChatServiceServer.
type ChatServer struct {
	UnimplementedChatServiceServer
}

// NewChatServer returns a ready-to-use ChatServer.
func NewChatServer() *ChatServer {
	return &ChatServer{}
}

// Chat echoes each received ChatMessage back to the sender.
//
// Contract:
//   - Receive messages from stream.Recv() in a loop until io.EOF.
//   - Echo each received message back via stream.Send() with the same id and text.
//   - When Recv() returns io.EOF (client closed send side), send remaining echoes and return nil.
//   - If Recv() returns any other error, return it immediately.
//   - If Send() returns an error, return it immediately.
//   - Use CONCURRENT goroutines for Recv and Send — do NOT call Send inside the same
//     goroutine as Recv (this serializes them and fails the fan-out test).
//
// Hint: use two goroutines — one for receiving, one for sending — coordinated via a channel.
// The recv goroutine sends messages to a channel; the send goroutine reads from that channel.
// When recv is done (io.EOF), close the channel; the send goroutine drains and exits.
func (s *ChatServer) Chat(stream ChatService_ChatServer) error {
	_ = io.EOF // keep import
	panic("implement me")
}
EOF

# ── visible test ──────────────────────────────────────────────────────────────
cat > "$WORK/chat_test.go" << 'EOF'
package chat07_test

import (
	"context"
	"io"
	"net"
	"testing"

	chat "dojo/chat07"

	"google.golang.org/grpc"
	"google.golang.org/grpc/credentials/insecure"
	"google.golang.org/grpc/test/bufconn"
)

func newConn(t *testing.T) chat.ChatServiceClient {
	t.Helper()
	lis := bufconn.Listen(1 << 20)
	srv := grpc.NewServer()
	chat.RegisterChatServiceServer(srv, chat.NewChatServer())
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
	return chat.NewChatServiceClient(conn)
}

func TestChat_basic_echo(t *testing.T) {
	client := newConn(t)
	stream, err := client.Chat(context.Background())
	if err != nil {
		t.Fatalf("Chat: %v", err)
	}

	messages := []*chat.ChatMessage{
		{Id: "1", Text: "hello"},
		{Id: "2", Text: "world"},
	}

	for _, msg := range messages {
		if err := stream.Send(msg); err != nil {
			t.Fatalf("Send: %v", err)
		}
	}
	stream.CloseSend()

	var received []*chat.ChatMessage
	for {
		msg, err := stream.Recv()
		if err == io.EOF {
			break
		}
		if err != nil {
			t.Fatalf("Recv: %v", err)
		}
		received = append(received, msg)
	}

	if len(received) != len(messages) {
		t.Fatalf("want %d echoes, got %d", len(messages), len(received))
	}
	for i, got := range received {
		want := messages[i]
		if got.Id != want.Id || got.Text != want.Text {
			t.Fatalf("echo[%d]: want {%s,%s}, got {%s,%s}",
				i, want.Id, want.Text, got.Id, got.Text)
		}
	}
}
EOF

echo ""
echo "Work directory : $WORK"
echo ""
echo "Task: implement Chat() in server.go using two goroutines (recv + send)."
echo ""
echo "Run local tests : cd $WORK && go test ./..."
echo "Verify + flag   : bash courses/course-45-grpc-protobuf/challenges/07-bidi-chat/verify.sh"
