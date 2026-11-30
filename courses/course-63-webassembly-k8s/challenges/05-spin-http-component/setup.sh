#!/usr/bin/env bash
set -euo pipefail

WORK_DIR="$HOME/.kube-dojo-work/webassembly-k8s/05-spin-http-component"

echo "==> Setting up: Spin HTTP Component"
mkdir -p "$WORK_DIR/src"

cat > "$WORK_DIR/Cargo.toml" << 'EOF'
[package]
name = "status"
version = "0.1.0"
edition = "2021"

[lib]
crate-type = ["cdylib"]

[dependencies]
spin-sdk = "3"

[profile.release]
opt-level = "s"
EOF

cat > "$WORK_DIR/spin.toml" << 'EOF'
spin_manifest_version = 2

[application]
name = "status-api"
version = "0.1.0"
authors = ["kube-dojo"]

[[trigger.http]]
route = "/api/status"
component = "status"

[component.status]
source = "target/wasm32-wasip1/release/status.wasm"
[component.status.build]
command = "cargo build --target wasm32-wasip1 --release"
watch = ["src/**/*.rs", "Cargo.toml"]
EOF

# Scaffold with a placeholder — learner must implement the handler
cat > "$WORK_DIR/src/lib.rs" << 'EOF'
use spin_sdk::http::{IncomingRequest, OutgoingResponse, ResponseOutparam, Headers};
use spin_sdk::http_component;

#[http_component]
fn handle(_req: IncomingRequest, response_out: ResponseOutparam) {
    // TODO: implement this handler
    // Must return HTTP 200 with Content-Type: application/json
    // and body: {"status":"ok","runtime":"spin"}
    let _ = response_out;
    unimplemented!("implement the handler");
}
EOF

echo ""
echo "==> Setup complete."
echo ""
echo "    Project: $WORK_DIR"
echo "    Source:  $WORK_DIR/src/lib.rs"
echo ""
echo "    1. Implement the handler in src/lib.rs"
echo "    2. Build: cd $WORK_DIR && spin build"
echo "    3. Test:  spin up  (in background)  &&  curl http://127.0.0.1:3000/api/status"
echo "    4. Verify: bash verify.sh"
