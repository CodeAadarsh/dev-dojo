# Spin HTTP Component

Fermyon Spin makes building WASM HTTP handlers as simple as writing a Rust function. This challenge has you implement a Spin component that returns a specific JSON response — then the verifier checks the compiled artifact is a valid WASM component with the correct exports.

## Mission

1. Run `bash setup.sh` — it creates a Spin project scaffold at `~/.kube-dojo-work/webassembly-k8s/05-spin-http-component/`
2. Implement the HTTP handler in `src/lib.rs`
3. Run `spin build` to compile
4. Run `bash verify.sh`

## Required Behavior

When a `GET /api/status` request arrives, your component must return:
- HTTP 200
- `Content-Type: application/json`
- Body: `{"status":"ok","runtime":"spin"}`

The exact JSON keys and values matter. The verifier checks them.

## Tools Required

- `spin` CLI: `curl -fsSL https://developer.fermyon.com/downloads/install.sh | bash`
- Rust with `wasm32-wasip1` target: `rustup target add wasm32-wasip1`
- `wasm-tools` for verification: `cargo install wasm-tools`

## Project Layout

```
05-spin-http-component/
  spin.toml
  src/lib.rs      ← implement this
  Cargo.toml
```

## spin.toml (created by setup.sh)

```toml
spin_manifest_version = 2

[application]
name = "status-api"
version = "0.1.0"

[[trigger.http]]
route = "/api/status"
component = "status"

[component.status]
source = "target/wasm32-wasip1/release/status.wasm"
[component.status.build]
command = "cargo build --target wasm32-wasip1 --release"
```

## Spin SDK Reference

```rust
use spin_sdk::http::{IncomingRequest, OutgoingResponse, ResponseOutparam, Headers};
use spin_sdk::http_component;

#[http_component]
fn handle(_req: IncomingRequest, response_out: ResponseOutparam) {
    let response = OutgoingResponse::new(
        200,
        &Headers::from_list(&[
            ("content-type".to_string(), b"application/json".to_vec()),
        ]).unwrap(),
    );
    ResponseOutparam::set(response_out, Ok(response));
    // Write body...
}
```

## Testing Locally

```bash
cd ~/.kube-dojo-work/webassembly-k8s/05-spin-http-component/
spin build
spin up &
curl http://127.0.0.1:3000/api/status
# Should return: {"status":"ok","runtime":"spin"}
kill %1  # stop spin
```
