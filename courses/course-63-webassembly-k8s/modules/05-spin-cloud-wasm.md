# Spin & Cloud WASM: Fermyon Spin Framework

> **Module 05 · Course 63** — Fermyon Spin is the most developer-friendly way to build and deploy WASM cloud applications. This module covers the Spin programming model, HTTP and Redis triggers, component composition, and the SpinApp CRD for deploying Spin apps on Kubernetes.

---

## What Is Spin?

Spin is an open-source framework by Fermyon for building cloud applications as WASM components. It handles:
- **Triggers**: HTTP, Redis, MQTT, cron — ways for external events to invoke your component
- **SDK**: Rust, Go, TypeScript, Python SDKs that abstract WASI HTTP into ergonomic APIs
- **Local development**: `spin up` runs your app locally with live reload
- **Deployment**: Fermyon Cloud or any Kubernetes cluster with KWasm + Spin operator

The key insight: a Spin component handles exactly one trigger invocation. No server loop, no listening socket — Spin manages that. Your code is a pure function: request in, response out.

---

## Installation

```bash
curl -fsSL https://developer.fermyon.com/downloads/install.sh | bash
# Or via Homebrew
brew tap fermyon/tap && brew install spin

spin --version
```

For building Rust components:
```bash
rustup target add wasm32-wasip1
cargo install --locked cargo-component
```

---

## `spin.toml`: The Application Manifest

```toml
spin_manifest_version = 2

[application]
name = "hello-spin"
version = "0.1.0"
authors = ["you@example.com"]

[[trigger.http]]
route = "/hello"
component = "hello"

[component.hello]
source = "target/wasm32-wasip1/release/hello.wasm"
[component.hello.build]
command = "cargo build --target wasm32-wasip1 --release"
watch = ["src/**/*.rs", "Cargo.toml"]
```

Each `[[trigger.http]]` maps a URL route to a component. The component is a `.wasm` file (or a URL to one). `spin build` runs the build commands; `spin up` starts the HTTP server.

---

## HTTP Trigger: Rust

```toml
# Cargo.toml
[package]
name = "hello"
version = "0.1.0"
edition = "2021"

[lib]
crate-type = ["cdylib"]

[dependencies]
spin-sdk = "3"
serde = { version = "1", features = ["derive"] }
serde_json = "1"
```

```rust
use spin_sdk::http::{IncomingRequest, OutgoingResponse, ResponseOutparam};
use spin_sdk::http_component;

#[http_component]
fn handle(req: IncomingRequest, res: ResponseOutparam) {
    let path = req.path_with_query().unwrap_or_default();
    let body = serde_json::json!({
        "path": path,
        "method": req.method().to_string(),
        "message": "hello from spin"
    });
    let response = OutgoingResponse::new(200, &[
        ("content-type", "application/json"),
    ]);
    response.send(body.to_string().into_bytes()).unwrap();
    ResponseOutparam::set(res, Ok(response));
}
```

Build and run:
```bash
spin build
spin up
curl http://localhost:3000/hello
```

The `#[http_component]` macro wires your function to the `wasi:http/incoming-handler` interface. No `main()`, no TCP socket setup.

---

## HTTP Trigger: TypeScript

```typescript
// src/index.ts
import { AutoRouter } from "itty-router";
import { ResponseBuilder } from "@fermyon/spin-sdk";

const router = AutoRouter();

router.get("/hello", ({ params }) => ({
    message: "hello from spin",
    name: params.name ?? "world",
}));

export default {
    async fetch(req: Request): Promise<Response> {
        return router.fetch(req);
    },
};
```

```bash
spin new -t http-ts hello-ts
cd hello-ts
spin build
spin up
```

TypeScript components use the same WASI HTTP interface but wrapped in a familiar `fetch`-style API.

---

## Key/Value Store

Spin provides a built-in key/value store (backed by SQLite locally, Redis or Fermyon Cloud's KV in production):

```rust
use spin_sdk::key_value::Store;

#[http_component]
fn handle(req: IncomingRequest, res: ResponseOutparam) {
    let store = Store::open_default().unwrap();
    let count = store.get("visits")
        .unwrap_or(None)
        .and_then(|b| String::from_utf8(b).ok())
        .and_then(|s| s.parse::<u64>().ok())
        .unwrap_or(0);
    store.set("visits", (count + 1).to_string().as_bytes()).unwrap();
    // ...
}
```

In `spin.toml`:
```toml
[component.hello.key_value_stores]
default = "default"
```

---

## Redis Trigger

Spin can subscribe to Redis Pub/Sub channels:

```toml
[[trigger.redis]]
address = "redis://localhost:6379"
channel = "events"
component = "event-handler"
```

```rust
use spin_sdk::{redis_component, redis::Payload};

#[redis_component]
fn handle(message: Payload) -> anyhow::Result<()> {
    println!("Received: {:?}", message);
    Ok(())
}
```

---

## Component Composition

A Spin app can compose multiple WASM components that communicate via WIT interfaces. Component A calls Component B's exported function without going through HTTP:

```toml
# spin.toml
[[trigger.http]]
route = "/..."
component = "gateway"

[component.gateway]
source = "gateway.wasm"
[component.gateway.dependencies]
"my:auth" = { path = "auth.wasm" }
```

Component `gateway.wasm` imports the `my:auth` interface; Spin wires it to `auth.wasm` at startup. This is *in-process composition*: no network hop, no serialization overhead beyond the canonical ABI.

---

## SpinApp CRD: Kubernetes Deployment

The Spin operator for Kubernetes introduces a `SpinApp` CRD:

```yaml
apiVersion: core.spinoperator.dev/v1alpha1
kind: SpinApp
metadata:
  name: hello-spin
spec:
  image: "ttl.sh/hello-spin:1h"
  replicas: 2
  executor: containerd-shim-spin
```

The operator translates this into a Deployment whose Pods use the `containerd-shim-spin` RuntimeClass. The shim runs the `.wasm` directly in Wasmtime — no container process, no container image layers (the image IS the component).

Install the operator:
```bash
helm install spin-operator \
  --namespace spin-operator \
  --create-namespace \
  --version 0.4.0 \
  --wait \
  oci://ghcr.io/spinkube/charts/spin-operator
```

---

## SpinKube Architecture

```
kubectl apply -f spinapp.yaml
       │
       ▼
spin-operator (Deployment in spin-operator ns)
       │
       │ creates
       ▼
Deployment (name: hello-spin)
  spec.template.spec.runtimeClassName: containerd-shim-spin
       │
       ▼
kubelet → containerd → containerd-shim-spin plugin
                              │
                              ▼
                        Wasmtime runtime (JIT)
                              │
                              ▼
                        WASM component (from OCI image)
```

The containerd shim replaces `runc`/`runC` — instead of running a Linux process, it runs a WASM module directly. No container FS, no container process table entry, no container network namespace (unless using CNI).

---

## OCI Images for WASM

WASM workloads in Kubernetes are packaged as OCI artifacts (not standard container images):

```bash
# Using wasm-to-oci or spin registry push
spin registry push ttl.sh/hello-spin:1h

# Or with oras
oras push ttl.sh/hello-spin:1h \
  --media-type application/vnd.fermyon.spin.application.v1+config \
  spin.toml \
  target/wasm32-wasip1/release/hello.wasm
```

The OCI image contains the `.wasm` file and `spin.toml`, not a filesystem layer. The containerd shim unpacks and runs the `.wasm` directly.

---

## Key Takeaways

1. Spin components are event-driven functions: no server loop, no main thread — Spin invokes them per request.
2. `spin.toml` maps triggers (HTTP routes, Redis channels) to component files.
3. The `#[http_component]` macro wires Rust code to `wasi:http/incoming-handler` without boilerplate.
4. Component composition in Spin allows in-process calls between WASM modules via WIT interfaces.
5. SpinApp CRD + spin-operator = Kubernetes-native WASM deployment with no container image layers.
6. WASM OCI images contain the `.wasm` artifact itself, not filesystem layers — unpacked and JIT-compiled at runtime.

---

## Debugging Spin Applications

| Symptom | Likely cause | Fix |
|---------|-------------|-----|
| `spin build` fails: `could not find wasm32-wasip1 target` | Rust target not installed | Run `rustup target add wasm32-wasip1` |
| `spin up` starts but requests return 500 | The component panicked; Spin converts unhandled panics to 500 | Run `spin up --log-dir /tmp/spin-logs` and inspect the log file for the panic message |
| Route not matching: `404 Not Found` for a path you defined | Route in `spin.toml` does not match the request path, or stale build | Check that `[[trigger.http]] route` matches exactly; run `spin build && spin up` |
| Key/value `Store::open_default()` fails with error | `key_value_stores` not declared in `spin.toml` for the component | Add `[component.NAME.key_value_stores] default = "default"` to `spin.toml` |
| `SpinApp` pod stuck `ContainerCreating` | RuntimeClass `containerd-shim-spin` not installed on the node | Check KWasm has provisioned the spin shim: `kubectl get runtimeclass` |
| OCI push fails: `unsupported media type` | Registry does not support WASM OCI artifacts | Use `ttl.sh` for testing or a registry with WASM artifact support (GHCR, ECR) |
| Component composition fails: import not found | `[component.NAME.dependencies]` references a WIT interface not exported by the dependency | Inspect both components with `wasm-tools component wit`; ensure interface names and package versions match |
| TypeScript component returns empty response | `export default { fetch }` not implemented or the router is not wired to the export | Ensure `export default { async fetch(req) { return router.fetch(req); } }` is present |

### Diagnose each

```bash
# Check spin version and available templates
spin --version
spin templates list

# View component logs from spin up
spin up --log-dir /tmp/spin-logs
cat /tmp/spin-logs/app.log

# Inspect deployed SpinApp status on Kubernetes
kubectl describe spinapp hello-spin -n default
kubectl get events -n default --sort-by=.lastTimestamp | tail -20

# Check OCI artifact contents after pulling
oras pull ttl.sh/my-app:latest
wasm-objdump -h *.wasm
```

---

## Checkpoint

You're ready for the next module when you can, without looking anything up:

1. Describe the Spin execution model: when does your component function get called, what arguments does it receive, and what must it return?
2. Explain the `[[trigger.http]]` stanza in `spin.toml` — what is mapped to what, and what happens if two triggers share the same route?
3. Walk through the `#[http_component]` macro's role: what WASI interface does it wire to, and what would you have to write without it?
4. How does Spin's key/value store work in local development versus in production on Fermyon Cloud or a Kubernetes cluster?
5. Explain what the `SpinApp` CRD does when you apply it — what Kubernetes resources does the spin-operator create, and what runtime executes the WASM?
6. Describe how component composition works in Spin: how is dependency resolution done, and what protocol do components use to communicate?
7. What is a WASM OCI artifact — how does it differ from a standard container image, and what does it contain?
8. Why does a Spin component have no `main()` function and no TCP socket listener, and what handles those concerns instead?

➡ Next: Module 06 — KWasm Operator: Running WASM Workloads in Kubernetes
