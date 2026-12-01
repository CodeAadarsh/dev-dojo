#!/usr/bin/env bash
# Setup for challenge 06-grpc-bidirectional-stream
set -euo pipefail

SLUG="06-grpc-bidirectional-stream"
WORK="$HOME/.kube-dojo-work/rust-cloud-native/$SLUG"
mkdir -p "$WORK/src" "$WORK/proto" "$WORK/tests"

cat > "$WORK/Cargo.toml" << 'EOF'
[package]
name = "grpc-bidi-stream"
version = "0.1.0"
edition = "2021"

[dependencies]
tonic = "0.11"
prost = "0.12"
tokio = { version = "1", features = ["full"] }
tokio-stream = { version = "0.1", features = ["net"] }

[dev-dependencies]
tokio = { version = "1", features = ["full"] }

[build-dependencies]
tonic-build = "0.11"
EOF

cat > "$WORK/build.rs" << 'EOF'
fn main() -> Result<(), Box<dyn std::error::Error>> {
    tonic_build::configure()
        .build_server(true)
        .build_client(true)
        .compile(&["proto/counter.proto"], &["proto"])?;
    Ok(())
}
EOF

cat > "$WORK/proto/counter.proto" << 'EOF'
syntax = "proto3";
package counter;

service CounterService {
    // Bidirectional streaming: client sends values, server replies with running total.
    rpc Count(stream CountRequest) returns (stream CountResponse);
}

message CountRequest  { int64 value = 1; }
message CountResponse { int64 running_total = 1; }
EOF

cat > "$WORK/src/lib.rs" << 'EOF'
pub mod counter {
    tonic::include_proto!("counter");
}
use counter::counter_service_server::{CounterService, CounterServiceServer};
use counter::{CountRequest, CountResponse};
use tokio_stream::wrappers::ReceiverStream;
use tonic::{transport::Server, Request, Response, Status, Streaming};
use tokio::sync::mpsc;

#[derive(Default)]
pub struct MyCounterService;

#[tonic::async_trait]
impl CounterService for MyCounterService {
    type CountStream = ReceiverStream<Result<CountResponse, Status>>;

    async fn count(
        &self,
        request: Request<Streaming<CountRequest>>,
    ) -> Result<Response<Self::CountStream>, Status> {
        // TODO: implement bidirectional streaming
        // - Receive each CountRequest from the inbound stream
        // - Maintain a running total (sum of all received values)
        // - After each received value, send a CountResponse with the current running_total
        // - Return when the inbound stream is exhausted
        todo!("implement the bidirectional count handler")
    }
}

pub async fn start_server(addr: std::net::SocketAddr) -> Result<(), Box<dyn std::error::Error>> {
    Server::builder()
        .add_service(CounterServiceServer::new(MyCounterService))
        .serve(addr)
        .await?;
    Ok(())
}
EOF

cat > "$WORK/src/main.rs" << 'EOF'
use grpc_bidi_stream::start_server;

#[tokio::main]
async fn main() -> Result<(), Box<dyn std::error::Error>> {
    let addr = "0.0.0.0:50052".parse()?;
    println!("CounterService listening on {addr}");
    start_server(addr).await
}
EOF

cat > "$WORK/tests/integration_test.rs" << 'EOF'
use grpc_bidi_stream::counter::counter_service_client::CounterServiceClient;
use grpc_bidi_stream::counter::CountRequest;
use grpc_bidi_stream::start_server;
use tokio_stream::iter;

#[tokio::test]
async fn test_bidi_running_total() {
    // Pick a random high port to avoid conflicts
    let addr: std::net::SocketAddr = "127.0.0.1:50099".parse().unwrap();

    // Start the server in the background
    tokio::spawn(start_server(addr));
    // Brief pause for server to bind
    tokio::time::sleep(std::time::Duration::from_millis(100)).await;

    // Connect client
    let mut client = CounterServiceClient::connect(format!("http://{addr}"))
        .await
        .expect("failed to connect to server");

    // Send values [1, 2, 3, 4, 5]
    let requests = iter(vec![1i64, 2, 3, 4, 5].into_iter().map(|v| CountRequest { value: v }));

    let mut response_stream = client
        .count(requests)
        .await
        .expect("count RPC failed")
        .into_inner();

    // Collect all responses
    let mut totals = Vec::new();
    while let Some(resp) = response_stream.message().await.expect("stream error") {
        totals.push(resp.running_total);
    }

    // Expected running totals: [1, 3, 6, 10, 15]
    assert_eq!(totals, vec![1, 3, 6, 10, 15], "running totals mismatch: {:?}", totals);
    println!("All running totals correct: {:?}", totals);
}
EOF

echo "Setup complete: $WORK"
echo "Implement the TODO in src/lib.rs"
echo "Run: cargo test to execute the integration test"