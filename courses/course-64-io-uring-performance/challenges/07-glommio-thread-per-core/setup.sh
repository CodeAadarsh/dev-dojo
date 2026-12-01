#!/usr/bin/env bash
set -euo pipefail

CONTAINER="dojo-uring-glommio"
WORK_DIR="$HOME/.kube-dojo-work/io-uring-performance/07-glommio-thread-per-core"

echo "=== Challenge 07: Glommio Thread-per-Core ==="
echo ""

docker rm -f "$CONTAINER" 2>/dev/null || true
mkdir -p "$WORK_DIR"

echo "[1/4] Launching privileged Linux container for Glommio (requires Linux + io_uring)..."
docker run -d \
  --privileged \
  --name "$CONTAINER" \
  -v "$WORK_DIR":/workspace \
  rust:1.80-bookworm \
  sleep infinity

echo "[2/4] Installing Rust toolchain and dependencies..."
docker exec "$CONTAINER" bash -c "
  apt-get update -qq 2>/dev/null
  apt-get install -y -qq liburing-dev pkg-config 2>/dev/null
  echo 'done'
"

echo "[3/4] Creating Rust scaffold..."
docker exec "$CONTAINER" bash -c "
  mkdir -p /workspace/src /workspace/tests

  cat > /workspace/Cargo.toml << 'TOML'
[package]
name = \"glommio-server\"
version = \"0.1.0\"
edition = \"2021\"

[dependencies]
glommio = \"0.8\"
futures-lite = \"2\"

[dev-dependencies]
reqwest = { version = \"0.12\", features = [\"blocking\"] }
TOML

  cat > /workspace/src/main.rs << 'RSEOF'
//! Challenge 07: Glommio Thread-per-Core HTTP Server
//!
//! Fill in the TODO sections to implement a thread-per-core HTTP server.
//! The server listens on port 9083 with SO_REUSEPORT, so multiple executors
//! can bind the same port and the kernel load-balances connections.

use glommio::{LocalExecutorBuilder, Placement};
use glommio::net::TcpListener;
use futures_lite::io::{AsyncReadExt, AsyncWriteExt};

pub const PORT: u16 = 9083;
pub const MAX_CONNECTIONS: usize = 10;

static HTTP_200: &[u8] = b\"HTTP/1.1 200 OK\r\nContent-Length: 2\r\nConnection: close\r\n\r\nOK\";

/// Runs the server on a single executor (single CPU core).
/// Accepts up to max_connections, then returns.
pub async fn run_server(max_connections: usize) {
    // TODO 1: bind a TcpListener on PORT with SO_REUSEPORT
    //
    // let listener = TcpListener::bind(format!(\"0.0.0.0:{PORT}\"))
    //     .expect(\"bind failed\");
    //
    // Note: Glommio's TcpListener automatically sets SO_REUSEPORT.

    let mut served = 0usize;

    // TODO 2: accept loop — accept, read, send HTTP 200, close
    //
    // while served < max_connections {
    //     let (mut stream, _addr) = listener.accept().await.expect(\"accept failed\");
    //
    //     // Spawn a local task to handle this connection so we can keep accepting
    //     glommio::spawn_local(async move {
    //         let mut buf = vec![0u8; 4096];
    //         match stream.read(&mut buf).await {
    //             Ok(n) if n > 0 => {
    //                 let _ = stream.write_all(HTTP_200).await;
    //             }
    //             _ => {}
    //         }
    //         // stream is closed when dropped
    //     })
    //     .detach();
    //
    //     served += 1;
    // }

    println!(\"GLOMMIO_OK: served={served}\");
}

fn main() {
    // TODO 3: launch one LocalExecutor and run run_server(MAX_CONNECTIONS) on it
    //
    // LocalExecutorBuilder::new(Placement::Fixed(0))
    //     .spawn(|| async move {
    //         run_server(MAX_CONNECTIONS).await;
    //     })
    //     .expect(\"executor spawn failed\")
    //     .join()
    //     .expect(\"executor failed\");

    println!(\"Implement the TODOs first!\");
}
RSEOF

  cat > /workspace/tests/integration_test.rs << 'RSEOF'
//! Integration test: starts the server in a background thread,
//! sends 10 sequential HTTP requests, asserts each returns \"OK\".
use std::thread;
use std::time::Duration;

#[test]
fn test_server_handles_10_requests() {
    // Start server in background thread
    let server_thread = thread::spawn(|| {
        use glommio::{LocalExecutorBuilder, Placement};
        LocalExecutorBuilder::new(Placement::Fixed(0))
            .spawn(|| async move {
                glommio_server::run_server(10).await;
            })
            .expect(\"executor spawn\")
            .join()
            .expect(\"executor join\");
    });

    // Wait for server to start
    thread::sleep(Duration::from_millis(300));

    let client = reqwest::blocking::Client::builder()
        .timeout(Duration::from_secs(5))
        .build()
        .unwrap();

    let mut failures = 0;
    for i in 0..10 {
        match client.get(format!(\"http://127.0.0.1:{}/\", glommio_server::PORT)).send() {
            Ok(resp) => {
                let body = resp.text().unwrap_or_default();
                if body != \"OK\" {
                    eprintln!(\"request {i}: expected 'OK', got '{body}'\");
                    failures += 1;
                }
            }
            Err(e) => {
                eprintln!(\"request {i} failed: {e}\");
                failures += 1;
            }
        }
    }

    server_thread.join().unwrap();
    assert_eq!(failures, 0, \"{failures} out of 10 requests failed\");
    println!(\"GLOMMIO_TEST_OK: 10/10 requests succeeded\");
}
RSEOF

  cat > /workspace/src/lib.rs << 'RSEOF'
mod main_impl {
    pub use crate::*;
}

pub use crate::run_server as run_server;

pub const PORT: u16 = crate::PORT;
RSEOF
"

# Fix lib.rs — it needs to re-export from main.rs properly via a lib target
docker exec "$CONTAINER" bash -c "
  cat > /workspace/src/lib.rs << 'RSEOF'
pub use glommio_server_lib::*;
RSEOF

  # Actually restructure: move run_server and PORT to lib.rs, keep main.rs minimal
  cat > /workspace/src/lib.rs << 'RSEOF'
use glommio::net::TcpListener;
use futures_lite::io::{AsyncReadExt, AsyncWriteExt};

pub const PORT: u16 = 9083;
pub const MAX_CONNECTIONS: usize = 10;

static HTTP_200: &[u8] = b\"HTTP/1.1 200 OK\r\nContent-Length: 2\r\nConnection: close\r\n\r\nOK\";

/// Runs the server on a single executor (single CPU core).
/// Accepts max_connections connections, then returns.
pub async fn run_server(max_connections: usize) {
    // TODO 1: bind TcpListener on PORT
    // TODO 2: accept loop
}
RSEOF

  cat > /workspace/src/main.rs << 'RSEOF'
use glommio::{LocalExecutorBuilder, Placement};
use glommio_server::{run_server, MAX_CONNECTIONS};

fn main() {
    // TODO 3: launch LocalExecutor on CPU 0, run run_server(MAX_CONNECTIONS)
    println!(\"Implement the TODOs in src/lib.rs first!\");
}
RSEOF
"

echo "[4/4] Setup complete."
echo ""
echo "========================================================"
echo " Challenge 07: Glommio Thread-per-Core"
echo "========================================================"
echo ""
echo " Enter the container:"
echo "   docker exec -it $CONTAINER bash"
echo ""
echo " Inside the container:"
echo "   cd /workspace"
echo "   # Edit src/lib.rs — fill in TODO 1 and 2 (run_server)"
echo "   # Edit src/main.rs — fill in TODO 3 (LocalExecutorBuilder)"
echo "   cargo test 2>&1 | tail -20"
echo ""
echo " Host work dir: $WORK_DIR"
echo ""
echo " Verify from host:"
echo "   bash courses/course-64-io-uring-performance/challenges/07-glommio-thread-per-core/verify.sh"
echo "========================================================"
