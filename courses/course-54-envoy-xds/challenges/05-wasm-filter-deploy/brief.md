# WASM Filter: Deploy Path Logger

The WASM revolution in service mesh allows custom request processing logic to be deployed as compiled bytecode — no Envoy recompile, no Lua limitations, any language. Your task is to compile the provided Go proxy-wasm filter and deploy it to Envoy.

## Context

`setup.sh` creates:
- `~/.kube-dojo-work/course-54/05-wasm-filter-deploy/main.go` — the proxy-wasm Go source
- `~/.kube-dojo-work/course-54/05-wasm-filter-deploy/Makefile` — build + push commands
- `envoy-wasm-config` ConfigMap — Envoy config with the WASM filter pointing at `/etc/envoy/wasm/filter.wasm`
- `wasm-filter` ConfigMap — initially empty; you fill it with the compiled WASM binary
- `envoy-wasm` Deployment — mounts both ConfigMaps

## Mission

1. Install TinyGo (the WASM-capable Go compiler): `brew install tinygo` on macOS
2. `cd ~/.kube-dojo-work/course-54/05-wasm-filter-deploy`
3. `go mod tidy`
4. `make build` — compiles `filter.wasm`
5. `make push` — base64-encodes and patches the `wasm-filter` ConfigMap, restarts Envoy

The Makefile handles the base64 encoding and `kubectl patch` for you.

## Verify

```bash
bash courses/course-54-envoy-xds/challenges/05-wasm-filter-deploy/verify.sh
```

The verifier sends a test request and checks Envoy logs for `[dojo-wasm] path_logger request path:`.
