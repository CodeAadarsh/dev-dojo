# Envoy WASM Filters

The Lua filter covers simple header manipulation. The ExtAuthz filter covers policy enforcement via an external call. Neither is suitable for complex, stateful, low-latency request transformations that need to run in-process without an external hop. That is the niche for WebAssembly (WASM) filters: custom logic compiled to a sandboxed bytecode format, running inside the Envoy process at near-native speed, written in any language with a proxy-wasm SDK.

---

## 1. The proxy-wasm ABI

**proxy-wasm** is a specification for a WebAssembly application binary interface (ABI) that defines how a WASM module interacts with its host (Envoy, Istio, Nginx, or any other proxy that implements the ABI). It is not Envoy-specific — a proxy-wasm module compiled for Envoy also runs in Istio's Envoy sidecar and in nginx-wasm.

The ABI defines two sets of functions:
- **Host exports** (called by the WASM module to interact with the proxy): `proxy_get_header_map_value`, `proxy_set_header_map_value`, `proxy_send_local_response`, `proxy_log`, `proxy_get_property`, etc.
- **Module exports** (called by the host to trigger your module): `proxy_on_request_headers`, `proxy_on_request_body`, `proxy_on_response_headers`, `proxy_on_response_body`, `proxy_on_log`

Your filter implements the module exports. The proxy calls them at the appropriate point in the request lifecycle.

---

## 2. Filter Lifecycle

A WASM filter has two objects:
- **Root context** (singleton per VM): initialized once; handles configuration, background timers, shared state
- **HTTP context** (one per request): handles request/response headers and body

```
Envoy starts WASM VM
      │
      ▼
Root context created
      ├── on_configure(config_bytes) → parse filter config
      └── on_start() → optional background work
      
Request arrives
      │
      ▼
HTTP context created for this request
      ├── on_request_headers(headers, end_stream) → inspect/modify/reject
      ├── on_request_body(body_size, end_stream) → inspect/modify request body
      ├── on_response_headers(headers, end_stream) → inspect/modify response
      ├── on_response_body(body_size, end_stream) → inspect/modify response body
      └── on_log() → after response sent; log-only phase
```

The return value from each `on_*` function controls flow:
- `Continue`: proceed to the next filter
- `Pause`: buffer; call `resume_http_request()` / `resume_http_response()` when ready
- `StopIterationAndBuffer`: buffer the body; wait for the full body before `on_body` is called

---

## 3. Writing a WASM Filter in Go

The `github.com/tetratelabs/proxy-wasm-go-sdk` provides Go bindings for the proxy-wasm ABI. TinyGo compiles the Go code to WASM.

```go
package main

import (
    "github.com/tetratelabs/proxy-wasm-go-sdk/proxywasm"
    "github.com/tetratelabs/proxy-wasm-go-sdk/proxywasm/types"
)

func main() {}

func init() {
    proxywasm.SetVMContext(&vmContext{})
}

type vmContext struct{}
func (*vmContext) NewPluginContext(contextID uint32) types.PluginContext {
    return &pluginContext{}
}

type pluginContext struct{}
func (*pluginContext) NewHttpContext(contextID uint32) types.HttpContext {
    return &httpContext{contextID: contextID}
}

type httpContext struct {
    types.DefaultHttpContext
    contextID uint32
}

func (ctx *httpContext) OnHttpRequestHeaders(numHeaders int, endOfStream bool) types.Action {
    path, err := proxywasm.GetHttpRequestHeader(":path")
    if err != nil {
        proxywasm.LogErrorf("failed to get path: %v", err)
        return types.ActionContinue
    }
    proxywasm.LogInfof("[wasm-path-logger] request path: %s", path)
    
    // Add a custom header to the upstream request
    if err := proxywasm.AddHttpRequestHeader("x-wasm-processed", "true"); err != nil {
        proxywasm.LogErrorf("failed to add header: %v", err)
    }
    return types.ActionContinue
}
```

Build with TinyGo:
```bash
tinygo build -o filter.wasm -scheduler=none -target=wasi ./
```

---

## 4. Writing a WASM Filter in Rust

The `proxy-wasm` crate provides Rust bindings:

```rust
use proxy_wasm::traits::*;
use proxy_wasm::types::*;

proxy_wasm::main! {{
    proxy_wasm::set_log_level(LogLevel::Info);
    proxy_wasm::set_http_context(|context_id, _| -> Box<dyn HttpContext> {
        Box::new(PathLoggerFilter { context_id })
    });
}}

struct PathLoggerFilter {
    context_id: u32,
}

impl HttpContext for PathLoggerFilter {
    fn on_http_request_headers(&mut self, _: usize, _: bool) -> Action {
        if let Some(path) = self.get_http_request_header(":path") {
            self.log(LogLevel::Info, &format!("[rust-wasm] request path: {}", path));
            self.set_http_request_header("x-wasm-filter", Some("rust-path-logger"));
        }
        Action::Continue
    }
}

impl Context for PathLoggerFilter {}
```

Build:
```bash
cargo build --release --target wasm32-wasi
# output: target/wasm32-wasi/release/filter.wasm
```

---

## 5. Deploying a WASM Filter to Envoy

Mount the WASM file into the Envoy container and reference it in the HTTP filter config:

```yaml
# ConfigMap carrying the WASM bytes (for small filters; use an initContainer for large ones)
apiVersion: v1
kind: ConfigMap
metadata:
  name: wasm-filter
  namespace: dojo-envoy
binaryData:
  filter.wasm: <base64-encoded wasm bytes>
---
# Envoy Deployment
volumes:
  - name: wasm-filter
    configMap:
      name: wasm-filter
volumeMounts:
  - name: wasm-filter
    mountPath: /etc/envoy/wasm
---
# envoy.yaml http_filters section
http_filters:
  - name: envoy.filters.http.wasm
    typed_config:
      "@type": type.googleapis.com/envoy.extensions.filters.http.wasm.v3.Wasm
      config:
        name: "path_logger"
        root_id: "path_logger_root"
        vm_config:
          vm_id: "path_logger_vm"
          runtime: "envoy.wasm.runtime.v8"
          code:
            local:
              filename: /etc/envoy/wasm/filter.wasm
  - name: envoy.filters.http.router
    typed_config:
      "@type": type.googleapis.com/envoy.extensions.filters.http.router.v3.Router
```

---

## 6. Deploying via EnvoyFilter (Istio/Envoy Gateway)

In Istio-based meshes or Envoy Gateway, you deploy WASM filters via the `EnvoyFilter` Kubernetes resource without touching the Envoy bootstrap config:

```yaml
apiVersion: networking.istio.io/v1alpha3
kind: EnvoyFilter
metadata:
  name: wasm-path-logger
  namespace: dojo-envoy
spec:
  configPatches:
    - applyTo: HTTP_FILTER
      match:
        context: SIDECAR_INBOUND
        listener:
          filterChain:
            filter:
              name: "envoy.filters.network.http_connection_manager"
              subFilter:
                name: "envoy.filters.http.router"
      patch:
        operation: INSERT_BEFORE
        value:
          name: envoy.filters.http.wasm
          typed_config:
            "@type": type.googleapis.com/udpa.type.v1.TypedStruct
            type_url: "type.googleapis.com/envoy.extensions.filters.http.wasm.v3.Wasm"
            value:
              config:
                name: path_logger
                vm_config:
                  runtime: envoy.wasm.runtime.v8
                  code:
                    remote:
                      http_uri:
                        uri: https://my-oci-registry/filter.wasm
                        cluster: "..."
                      sha256: "<sha256 of filter.wasm>"
```

The `remote` code source fetches the WASM binary from a URL. Envoy caches it and re-fetches when the sha256 changes.

---

## 7. Shared Data Between Requests

WASM filter instances are per-request and per-worker-thread. To share state across requests (e.g., a request counter), use the **shared data API**:

```go
// In root context (singleton):
func (ctx *pluginContext) OnPluginStart(pluginConfigurationSize int) types.OnPluginStartStatus {
    if err := proxywasm.SetSharedData("request_count", []byte("0"), 0); err != nil {
        // key already set by another VM; ignore
    }
    return types.OnPluginStartStatusOK
}

// In HTTP context (per-request):
func (ctx *httpContext) OnHttpRequestHeaders(numHeaders int, endOfStream bool) types.Action {
    value, cas, _ := proxywasm.GetSharedData("request_count")
    count := binary.LittleEndian.Uint64(value) + 1
    newValue := make([]byte, 8)
    binary.LittleEndian.PutUint64(newValue, count)
    proxywasm.SetSharedData("request_count", newValue, cas)  // CAS prevents race
    return types.ActionContinue
}
```

Shared data uses CAS (compare-and-swap) to prevent concurrent writes across threads. Retry the CAS on `ErrorCasMismatch`.

---

## Debugging

| Problem | Diagnostic |
|---------|-----------|
| WASM filter not loading | Check Envoy startup logs for `failed to load WASM module` |
| Filter crashes on request | Envoy logs show `[wasm] abort()`; check for nil pointer or OOB access |
| Filter compiled but doing nothing | Verify the filter name in vm_config matches the root_id; check `proxy_wasm::main!` initialization |
| Cannot access request body in filter | Add `StopIterationAndBuffer` return until the full body arrives; check `max_request_bytes` |

```bash
# Check WASM filter registration in runtime
kubectl exec -n dojo-envoy envoy-pod -- wget -qO- localhost:9901/runtime | grep wasm
# Check Envoy stats for WASM VM
kubectl exec -n dojo-envoy envoy-pod -- wget -qO- localhost:9901/stats | grep wasm
```

---

## Checkpoint

**1. What is the proxy-wasm ABI? Why is it important that it is not Envoy-specific?**

The proxy-wasm ABI is a specification that defines how a WASM module communicates with its host proxy (get/set headers, send responses, log). It is host-agnostic: a module compiled against proxy-wasm runs in Envoy, Istio, nginx-wasm, or any other conforming host without modification. This portability means you write a WASM filter once and run it across your entire infrastructure regardless of which proxy version is deployed.

**2. What is the difference between the Root context and the HTTP context in a WASM filter?**

The Root context is a singleton created once per WASM VM instance. It handles plugin configuration, background timers, and shared state initialization. The HTTP context is created per-request (or per-TCP connection). It handles `on_request_headers`, `on_request_body`, `on_response_headers`, `on_response_body`, and `on_log`. The Root context owns plugin-level state; the HTTP context handles individual request state.

**3. What does `StopIterationAndBuffer` return value do in `on_request_body`?**

It tells Envoy to buffer the request body and not call the next filter until the full body is available. Without this, `on_request_body` is called with partial chunks (streaming). With buffering, `on_request_body` is called once with the full body. Use it when you need to inspect or modify the entire body (e.g., JSON transformation). Note: this holds the connection open until buffering is complete — set an appropriate `max_request_bytes` limit.

**4. How do you share state across requests (across multiple HTTP contexts) in a WASM filter?**

Via the shared data API: `proxywasm.SetSharedData(key, value, cas)` and `proxywasm.GetSharedData(key)`. Shared data is accessible across all HTTP contexts in all VMs (across all worker threads). Use the CAS value returned by `GetSharedData` to prevent concurrent write races — if the CAS mismatches (another context wrote first), retry the get-modify-set loop.

**5. What is the `sha256` field in a remote WASM code source? What happens if the fetched binary does not match?**

The `sha256` field is the expected cryptographic hash of the WASM binary. Envoy verifies the hash after fetching the binary from the remote URL. If the hash does not match, Envoy refuses to load the module and logs an error. This is a security mechanism that prevents loading a modified or compromised WASM binary from a CDN or HTTP endpoint.

➡ Next up: **Gateway API & Envoy Gateway** — Kubernetes Gateway API resources, HTTPRoute, and Envoy Gateway architecture.
