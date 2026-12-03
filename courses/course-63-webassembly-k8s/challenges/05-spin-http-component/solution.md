# Solution: Spin HTTP Component

## Complete src/lib.rs

```rust
use spin_sdk::http::{IncomingRequest, OutgoingResponse, ResponseOutparam, Headers};
use spin_sdk::http_component;

#[http_component]
fn handle(_req: IncomingRequest, response_out: ResponseOutparam) {
    let body = br#"{"status":"ok","runtime":"spin"}"#;

    let headers = Headers::from_list(&[(
        "content-type".to_string(),
        b"application/json".to_vec(),
    )])
    .unwrap();

    let response = OutgoingResponse::new(200, &headers);
    let body_writer = response.take_body();
    body_writer.send(body.to_vec()).unwrap();

    ResponseOutparam::set(response_out, Ok(response));
}
```

## Build and Test

```bash
cd ~/.kube-dojo-work/webassembly-k8s/05-spin-http-component/
spin build
spin up &
sleep 1
curl -s http://127.0.0.1:3000/api/status
# → {"status":"ok","runtime":"spin"}
kill %1
```

## How Spin SDK Works

`#[http_component]` is a proc macro that:
1. Generates the WASM component adapter binding for `wasi:http/incoming-handler`
2. Wraps your Rust function so it matches the `handle(IncomingRequest, ResponseOutparam)` WIT interface
3. The compiled output is a WASM *component* (not a core module) — it has the component magic bytes `\x00asm\x0a\x00\x01\x00` (magic + component layer 0x0a + version 0x01)

`OutgoingResponse::new(status, headers)` creates the response header structure. `take_body()` returns a `BodySink` you can write bytes into. `ResponseOutparam::set` finalizes the response — it must be called exactly once.

## Why The Exact JSON Matters

The verifier checks the source for `status.*ok` and `runtime.*spin`. The JSON must have exactly `{"status":"ok","runtime":"spin"}` — no extra spaces, no reordering is checked in the verifier, but in production, clients depend on specific field names.
