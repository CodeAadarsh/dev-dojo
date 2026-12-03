#!/usr/bin/env bash
# setup.sh for 02-circuit-breaker-trigger
# Deploys Envoy in front of a slow backend. No circuit breakers configured initially.
# Idempotent — safe to re-run.
set -euo pipefail

NS="dojo-envoy"
ENVOY_IMAGE="envoyproxy/envoy:v1.30.1"

kubectl create namespace "$NS" --dry-run=client -o yaml | kubectl apply -f -

# ── Slow backend (sleeps 5s before responding) ───────────────────────────────
kubectl apply -n "$NS" -f - <<'EOF'
apiVersion: apps/v1
kind: Deployment
metadata:
  name: slow-backend
spec:
  replicas: 1
  selector:
    matchLabels:
      app: slow-backend
  template:
    metadata:
      labels:
        app: slow-backend
    spec:
      containers:
        - name: slow
          image: python:3.12-alpine
          command:
            - python3
            - -c
            - |
              import socket,time,threading
              def handle(c):
                c.recv(4096)
                time.sleep(5)
                c.sendall(b'HTTP/1.1 200 OK\r\nContent-Length: 2\r\n\r\nok')
                c.close()
              s=socket.socket()
              s.setsockopt(socket.SOL_SOCKET,socket.SO_REUSEADDR,1)
              s.bind(('',8080))
              s.listen(32)
              while True:
                c,_=s.accept()
                threading.Thread(target=handle,args=(c,),daemon=True).start()
          ports:
            - containerPort: 8080
---
apiVersion: v1
kind: Service
metadata:
  name: slow-backend
spec:
  selector:
    app: slow-backend
  ports:
    - port: 8080
      targetPort: 8080
EOF

# ── Curl pod for sending requests ────────────────────────────────────────────
kubectl apply -n "$NS" -f - <<'EOF'
apiVersion: v1
kind: Pod
metadata:
  name: curl-pod
  labels:
    app: curl-pod
spec:
  containers:
    - name: curl
      image: curlimages/curl:8.6.0
      command: ["sleep", "infinity"]
EOF

# ── Envoy config (NO circuit breakers — learner adds them) ──────────────────
kubectl apply -n "$NS" -f - <<'EOF'
apiVersion: v1
kind: ConfigMap
metadata:
  name: envoy-cb-config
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
                                cluster: slow_backend
                                timeout: 10s
                    http_filters:
                      - name: envoy.filters.http.router
                        typed_config:
                          "@type": type.googleapis.com/envoy.extensions.filters.http.router.v3.Router
      clusters:
        # TODO: Add circuit_breakers thresholds here:
        # circuit_breakers:
        #   thresholds:
        #     - priority: DEFAULT
        #       max_pending_requests: 1
        #       max_connections: 10
        #       max_requests: 10
        - name: slow_backend
          connect_timeout: 2s
          type: STRICT_DNS
          lb_policy: ROUND_ROBIN
          load_assignment:
            cluster_name: slow_backend
            endpoints:
              - lb_endpoints:
                  - endpoint:
                      address:
                        socket_address:
                          address: slow-backend
                          port_value: 8080
EOF

# ── Envoy Deployment ─────────────────────────────────────────────────────────
kubectl apply -n "$NS" -f - <<'EOF'
apiVersion: apps/v1
kind: Deployment
metadata:
  name: envoy-cb
spec:
  replicas: 1
  selector:
    matchLabels:
      app: envoy-cb
  template:
    metadata:
      labels:
        app: envoy-cb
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
            name: envoy-cb-config
EOF

echo ""
kubectl rollout status -n "$NS" deployment/slow-backend  --timeout=120s
kubectl rollout status -n "$NS" deployment/envoy-cb      --timeout=120s
kubectl wait pod -n "$NS" -l app=curl-pod --for=condition=Ready --timeout=60s
echo ""
echo "Task: Edit envoy-cb-config ConfigMap — add circuit_breakers to slow_backend cluster."
echo "kubectl edit configmap -n $NS envoy-cb-config"
echo ""
echo "Restart Envoy after editing:"
echo "kubectl rollout restart -n $NS deployment/envoy-cb"
echo ""
echo "Then send concurrent requests to trigger the overflow:"
echo "ENVOY_POD=\$(kubectl get pod -n $NS -l app=envoy-cb -o jsonpath='{.items[0].metadata.name}')"
echo "for i in 1 2 3; do kubectl exec -n $NS \$ENVOY_POD -- wget -qO- localhost:10000/ & done; wait"
