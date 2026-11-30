#!/usr/bin/env bash
# setup.sh for 05-wasm-filter-deploy
# Creates a work directory with Go WASM source + Makefile.
# Deploys Envoy with a WASM filter config pointing at a volume-mounted filter.wasm.
# Idempotent — safe to re-run.
set -euo pipefail

NS="dojo-envoy"
WORK="$HOME/.kube-dojo-work/course-54/05-wasm-filter-deploy"

kubectl create namespace "$NS" --dry-run=client -o yaml | kubectl apply -f -

mkdir -p "$WORK"

# ── Go source for proxy-wasm path logger filter ──────────────────────────────
cat > "$WORK/main.go" << 'GOEOF'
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
		proxywasm.LogErrorf("[dojo-wasm] failed to get path: %v", err)
		return types.ActionContinue
	}
	proxywasm.LogInfof("[dojo-wasm] path_logger request path: %s contextID=%d", path, ctx.contextID)
	if err := proxywasm.AddHttpRequestHeader("x-wasm-path-logged", "true"); err != nil {
		proxywasm.LogErrorf("[dojo-wasm] failed to add header: %v", err)
	}
	return types.ActionContinue
}
GOEOF

cat > "$WORK/go.mod" << 'GOMODEOF'
module github.com/dojo/wasm-path-logger

go 1.21

require github.com/tetratelabs/proxy-wasm-go-sdk v0.23.0
GOMODEOF

cat > "$WORK/Makefile" << 'MAKEEOF'
.PHONY: build push

build:
	tinygo build -o filter.wasm -scheduler=none -target=wasi ./
	@echo "Built filter.wasm ($(shell wc -c < filter.wasm) bytes)"

# Encode as base64 and update the ConfigMap binaryData
push: build
	BASE64=$$(base64 -i filter.wasm); \
	kubectl patch configmap -n dojo-envoy wasm-filter \
	  --type=json \
	  -p="[{\"op\":\"replace\",\"path\":\"/binaryData/filter.wasm\",\"value\":\"$$BASE64\"}]"
	kubectl rollout restart -n dojo-envoy deployment/envoy-wasm
	kubectl rollout status -n dojo-envoy deployment/envoy-wasm --timeout=60s
MAKEEOF

echo ""
echo "Go source written to: $WORK/main.go"
echo "Makefile written to:  $WORK/Makefile"

# ── Empty WASM filter ConfigMap (learner will push the compiled .wasm) ───────
kubectl apply -n "$NS" -f - <<'EOF'
apiVersion: v1
kind: ConfigMap
metadata:
  name: wasm-filter
  namespace: dojo-envoy
binaryData:
  filter.wasm: ""
EOF

# ── Backend ──────────────────────────────────────────────────────────────────
kubectl apply -n "$NS" -f - <<'EOF'
apiVersion: apps/v1
kind: Deployment
metadata:
  name: echo-wasm
spec:
  replicas: 1
  selector:
    matchLabels:
      app: echo-wasm
  template:
    metadata:
      labels:
        app: echo-wasm
    spec:
      containers:
        - name: echo
          image: hashicorp/http-echo:0.2.3
          args: ["-text=ok", "-listen=:8080"]
          ports:
            - containerPort: 8080
---
apiVersion: v1
kind: Service
metadata:
  name: echo-wasm
spec:
  selector:
    app: echo-wasm
  ports:
    - port: 8080
      targetPort: 8080
EOF

# ── Envoy config with WASM filter ────────────────────────────────────────────
kubectl apply -n "$NS" -f - <<'EOF'
apiVersion: v1
kind: ConfigMap
metadata:
  name: envoy-wasm-config
data:
  envoy.yaml: |
    admin:
      address:
        socket_address:
          address: 0.0.0.0
          port_value: 9901
    static_resources:
      listeners:
        - name: ingress
          address:
            socket_address:
              address: 0.0.0.0
              port_value: 10000
          filter_chains:
            - filters:
                - name: envoy.filters.network.http_connection_manager
                  typed_config:
                    "@type": type.googleapis.com/envoy.extensions.filters.network.http_connection_manager.v3.HttpConnectionManager
                    stat_prefix: ingress
                    route_config:
                      name: local_route
                      virtual_hosts:
                        - name: local
                          domains: ["*"]
                          routes:
                            - match:
                                prefix: "/"
                              route:
                                cluster: echo_wasm
                    http_filters:
                      - name: envoy.filters.http.wasm
                        typed_config:
                          "@type": type.googleapis.com/envoy.extensions.filters.http.wasm.v3.Wasm
                          config:
                            name: "dojo_path_logger"
                            root_id: "dojo_path_logger"
                            vm_config:
                              vm_id: "dojo_path_logger_vm"
                              runtime: "envoy.wasm.runtime.v8"
                              code:
                                local:
                                  filename: /etc/envoy/wasm/filter.wasm
                      - name: envoy.filters.http.router
                        typed_config:
                          "@type": type.googleapis.com/envoy.extensions.filters.http.router.v3.Router
      clusters:
        - name: echo_wasm
          connect_timeout: 1s
          type: STRICT_DNS
          load_assignment:
            cluster_name: echo_wasm
            endpoints:
              - lb_endpoints:
                  - endpoint:
                      address:
                        socket_address:
                          address: echo-wasm
                          port_value: 8080
EOF

# ── Envoy deployment with WASM volume ────────────────────────────────────────
kubectl apply -n "$NS" -f - <<'EOF'
apiVersion: apps/v1
kind: Deployment
metadata:
  name: envoy-wasm
spec:
  replicas: 1
  selector:
    matchLabels:
      app: envoy-wasm
  template:
    metadata:
      labels:
        app: envoy-wasm
    spec:
      containers:
        - name: envoy
          image: envoyproxy/envoy:v1.30.1
          args: ["-c", "/etc/envoy/envoy.yaml", "--log-level", "info"]
          ports:
            - containerPort: 10000
              name: http
            - containerPort: 9901
              name: admin
          volumeMounts:
            - name: envoy-config
              mountPath: /etc/envoy
            - name: wasm-filter
              mountPath: /etc/envoy/wasm
      volumes:
        - name: envoy-config
          configMap:
            name: envoy-wasm-config
        - name: wasm-filter
          configMap:
            name: wasm-filter
            items:
              - key: filter.wasm
                path: filter.wasm
EOF

echo ""
kubectl rollout status -n "$NS" deployment/echo-wasm  --timeout=120s
echo ""
echo "Setup complete."
echo ""
echo "Steps:"
echo "1. Install TinyGo: https://tinygo.org/getting-started/install/"
echo "2. cd $WORK"
echo "3. go mod tidy"
echo "4. make build   # compiles filter.wasm"
echo "5. make push    # patches ConfigMap + restarts Envoy"
echo ""
echo "If TinyGo is not available, a pre-built filter.wasm can be found at:"
echo "  https://github.com/tetratelabs/proxy-wasm-go-sdk/releases"
echo ""
echo "Verify: bash courses/course-54-envoy-xds/challenges/05-wasm-filter-deploy/verify.sh"
