#!/usr/bin/env bash
# setup.sh for 04-lua-header-injection
# Deploys Envoy in front of an echo-server that reflects request headers.
# Lua filter config is present but empty — learner writes the script.
# Idempotent — safe to re-run.
set -euo pipefail

NS="dojo-envoy"

kubectl create namespace "$NS" --dry-run=client -o yaml | kubectl apply -f -

# ── Echo server that reflects all request headers in the response body ───────
kubectl apply -n "$NS" -f - <<'EOF'
apiVersion: apps/v1
kind: Deployment
metadata:
  name: header-echo
spec:
  replicas: 1
  selector:
    matchLabels:
      app: header-echo
  template:
    metadata:
      labels:
        app: header-echo
    spec:
      containers:
        - name: echo
          image: mendhak/http-https-echo:33
          ports:
            - containerPort: 8080
          env:
            - name: HTTP_PORT
              value: "8080"
---
apiVersion: v1
kind: Service
metadata:
  name: header-echo
spec:
  selector:
    app: header-echo
  ports:
    - port: 8080
      targetPort: 8080
EOF

# ── Envoy config with empty Lua filter ──────────────────────────────────────
kubectl apply -n "$NS" -f - <<'EOF'
apiVersion: v1
kind: ConfigMap
metadata:
  name: envoy-lua-config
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
                                cluster: header_echo
                    http_filters:
                      - name: envoy.filters.http.lua
                        typed_config:
                          "@type": type.googleapis.com/envoy.extensions.filters.http.lua.v3.Lua
                          default_source_code:
                            inline_string: |
                              -- TODO: Write a Lua script here that:
                              -- 1. Gets the x-request-id header
                              -- 2. If nil or empty, adds x-request-id with value "dojo-" .. os.time()
                              function envoy_on_request(request_handle)
                              end
                              function envoy_on_response(response_handle)
                              end
                      - name: envoy.filters.http.router
                        typed_config:
                          "@type": type.googleapis.com/envoy.extensions.filters.http.router.v3.Router
      clusters:
        - name: header_echo
          connect_timeout: 1s
          type: STRICT_DNS
          load_assignment:
            cluster_name: header_echo
            endpoints:
              - lb_endpoints:
                  - endpoint:
                      address:
                        socket_address:
                          address: header-echo
                          port_value: 8080
EOF

# ── Envoy deployment ─────────────────────────────────────────────────────────
kubectl apply -n "$NS" -f - <<'EOF'
apiVersion: apps/v1
kind: Deployment
metadata:
  name: envoy-lua
spec:
  replicas: 1
  selector:
    matchLabels:
      app: envoy-lua
  template:
    metadata:
      labels:
        app: envoy-lua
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
            - name: config
              mountPath: /etc/envoy
      volumes:
        - name: config
          configMap:
            name: envoy-lua-config
EOF

echo ""
kubectl rollout status -n "$NS" deployment/header-echo --timeout=120s
kubectl rollout status -n "$NS" deployment/envoy-lua   --timeout=120s
echo ""
echo "Task: Edit the Lua script in envoy-lua-config ConfigMap."
echo "kubectl edit configmap -n $NS envoy-lua-config"
echo ""
echo "After editing: kubectl rollout restart -n $NS deployment/envoy-lua"
echo ""
echo "Verify: bash courses/course-54-envoy-xds/challenges/04-lua-header-injection/verify.sh"
