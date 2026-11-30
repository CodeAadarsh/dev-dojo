# Solution: WASM Filter Deploy

## Build the WASM Filter

```bash
cd ~/.kube-dojo-work/course-54/05-wasm-filter-deploy

# Install TinyGo if needed
brew install tinygo      # macOS
# or: snap install tinygo  # Ubuntu

# Download Go dependencies
go mod tidy

# Compile to WASM
tinygo build -o filter.wasm -scheduler=none -target=wasi ./
```

Expected output: `Built filter.wasm (N bytes)`

## Push to Kubernetes

```bash
make push
```

This runs:
```bash
BASE64=$(base64 -i filter.wasm)
kubectl patch configmap -n dojo-envoy wasm-filter \
  --type=json \
  -p="[{\"op\":\"replace\",\"path\":\"/binaryData/filter.wasm\",\"value\":\"$BASE64\"}]"
kubectl rollout restart -n dojo-envoy deployment/envoy-wasm
kubectl rollout status -n dojo-envoy deployment/envoy-wasm --timeout=60s
```

## Manual Verification

```bash
ENVOY_POD=$(kubectl get pod -n dojo-envoy -l app=envoy-wasm -o jsonpath='{.items[0].metadata.name}')

# Send a test request
kubectl exec -n dojo-envoy "$ENVOY_POD" -- wget -qO- localhost:10000/api/test

# Check Envoy logs for the WASM output
kubectl logs -n dojo-envoy "$ENVOY_POD" | grep dojo-wasm
# Expected: [dojo-wasm] path_logger request path: /api/test contextID=1
```

## Run the Verifier

```bash
bash courses/course-54-envoy-xds/challenges/05-wasm-filter-deploy/verify.sh
```

## Why It Works

TinyGo compiles the Go source to a WASM32-WASI binary. The proxy-wasm-go-sdk provides the ABI glue: it exports `proxy_on_request_headers` which Envoy calls for each request. The Envoy WASM filter config points `code.local.filename` at `/etc/envoy/wasm/filter.wasm`, which is mounted from the `wasm-filter` ConfigMap. Envoy loads the WASM module at startup, creates a VM per worker thread, and calls `OnHttpRequestHeaders` for every request.
