#!/usr/bin/env bash
# setup.sh for 06-outlier-detection-ejection
# Deploys Envoy with 2 backends: one healthy (200), one bad (500).
# Outlier detection NOT configured — learner adds it.
# Idempotent — safe to re-run.
set -euo pipefail

NS="dojo-envoy"

kubectl create namespace "$NS" --dry-run=client -o yaml | kubectl apply -f -

# ── Good backend (always 200) ────────────────────────────────────────────────
kubectl apply -n "$NS" -f - <<'EOF'
apiVersion: apps/v1
kind: Deployment
metadata:
  name: good-backend
spec:
  replicas: 1
  selector:
    matchLabels:
      app: good-backend
  template:
    metadata:
      labels:
        app: good-backend
    spec:
      containers:
        - name: good
          image: hashicorp/http-echo:0.2.3
          args: ["-text=good-200", "-listen=:8080"]
          ports:
            - containerPort: 8080
---
apiVersion: v1
kind: Service
metadata:
  name: good-backend
spec:
  selector:
    app: good-backend
  ports:
    - port: 8080
      targetPort: 8080
EOF

# ── Bad backend (always 500) ─────────────────────────────────────────────────
kubectl apply -n "$NS" -f - <<'EOF'
apiVersion: apps/v1
kind: Deployment
metadata:
  name: bad-backend
spec:
  replicas: 1
  selector:
    matchLabels:
      app: bad-backend
  template:
    metadata:
      labels:
        app: bad-backend
    spec:
      containers:
        - name: bad
          image: alpine:3.18
          command:
            - sh
            - -c
            - |
              while true; do
                printf "HTTP/1.1 500 Internal Server Error\r\nContent-Length: 5\r\n\r\nerror" | nc -l -p 8080
              done
          ports:
            - containerPort: 8080
---
apiVersion: v1
kind: Service
metadata:
  name: bad-backend
spec:
  selector:
    app: bad-backend
  ports:
    - port: 8080
      targetPort: 8080
EOF

# ── Envoy config (no outlier_detection — learner adds it) ────────────────────
kubectl apply -n "$NS" -f - <<'EOF'
apiVersion: v1
kind: ConfigMap
metadata:
  name: envoy-od-config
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
                                cluster: mixed_backends
                    http_filters:
                      - name: envoy.filters.http.router
                        typed_config:
                          "@type": type.googleapis.com/envoy.extensions.filters.http.router.v3.Router
      clusters:
        # TODO: Add outlier_detection block to this cluster:
        # outlier_detection:
        #   consecutive_5xx: 3
        #   base_ejection_time: 30s
        #   max_ejection_percent: 50
        #   enforcing_consecutive_5xx: 100
        - name: mixed_backends
          connect_timeout: 1s
          type: STATIC
          lb_policy: ROUND_ROBIN
          load_assignment:
            cluster_name: mixed_backends
            endpoints:
              - lb_endpoints:
                  - endpoint:
                      address:
                        socket_address:
                          address: good-backend
                          port_value: 8080
                  - endpoint:
                      address:
                        socket_address:
                          address: bad-backend
                          port_value: 8080
EOF

# ── Envoy deployment ─────────────────────────────────────────────────────────
kubectl apply -n "$NS" -f - <<'EOF'
apiVersion: apps/v1
kind: Deployment
metadata:
  name: envoy-od
spec:
  replicas: 1
  selector:
    matchLabels:
      app: envoy-od
  template:
    metadata:
      labels:
        app: envoy-od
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
            name: envoy-od-config
EOF

echo ""
kubectl rollout status -n "$NS" deployment/good-backend --timeout=120s
kubectl rollout status -n "$NS" deployment/bad-backend  --timeout=120s
kubectl rollout status -n "$NS" deployment/envoy-od     --timeout=120s
echo ""
echo "Task: Edit envoy-od-config ConfigMap — add outlier_detection to mixed_backends cluster."
echo "kubectl edit configmap -n $NS envoy-od-config"
echo "kubectl rollout restart -n $NS deployment/envoy-od"
echo ""
echo "Then send ~10 requests to trigger ejection:"
echo "ENVOY_POD=\$(kubectl get pod -n $NS -l app=envoy-od -o jsonpath='{.items[0].metadata.name}')"
echo "for i in \$(seq 1 10); do kubectl exec -n $NS \$ENVOY_POD -- wget -qO- localhost:10000/ 2>/dev/null; done"
