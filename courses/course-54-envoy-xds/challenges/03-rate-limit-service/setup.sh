#!/usr/bin/env bash
# setup.sh for 03-rate-limit-service
# Deploys Redis + envoyproxy/ratelimit + Envoy. Rate limit filter NOT yet wired — learner wires it.
# Idempotent — safe to re-run.
set -euo pipefail

NS="dojo-envoy"

kubectl create namespace "$NS" --dry-run=client -o yaml | kubectl apply -f -

# ── Redis ────────────────────────────────────────────────────────────────────
kubectl apply -n "$NS" -f - <<'EOF'
apiVersion: apps/v1
kind: Deployment
metadata:
  name: redis
spec:
  replicas: 1
  selector:
    matchLabels:
      app: redis
  template:
    metadata:
      labels:
        app: redis
    spec:
      containers:
        - name: redis
          image: redis:7.2-alpine
          ports:
            - containerPort: 6379
---
apiVersion: v1
kind: Service
metadata:
  name: redis
spec:
  selector:
    app: redis
  ports:
    - port: 6379
      targetPort: 6379
EOF

# ── ratelimit service config (10 req/min on generic_key=dojo_api) ────────────
kubectl apply -n "$NS" -f - <<'EOF'
apiVersion: v1
kind: ConfigMap
metadata:
  name: ratelimit-config
data:
  config.yaml: |
    domain: dojo_domain
    descriptors:
      - key: generic_key
        value: dojo_api
        rate_limit:
          unit: MINUTE
          requests_per_unit: 10
EOF

# ── envoyproxy/ratelimit deployment ──────────────────────────────────────────
kubectl apply -n "$NS" -f - <<'EOF'
apiVersion: apps/v1
kind: Deployment
metadata:
  name: ratelimit
spec:
  replicas: 1
  selector:
    matchLabels:
      app: ratelimit
  template:
    metadata:
      labels:
        app: ratelimit
    spec:
      containers:
        - name: ratelimit
          image: envoyproxy/ratelimit:master
          command: ["/bin/ratelimit"]
          env:
            - name: LOG_LEVEL
              value: "debug"
            - name: REDIS_SOCKET_TYPE
              value: "tcp"
            - name: REDIS_URL
              value: "redis:6379"
            - name: USE_STATSD
              value: "false"
            - name: RUNTIME_ROOT
              value: "/data"
            - name: RUNTIME_SUBDIRECTORY
              value: "ratelimit"
            - name: RUNTIME_WATCH_ROOT
              value: "false"
            - name: RUNTIME_IGNOREDOTFILES
              value: "true"
          volumeMounts:
            - name: config
              mountPath: /data/ratelimit/config
      volumes:
        - name: config
          configMap:
            name: ratelimit-config
      ports:
      - containerPort: 8081
        name: grpc
      - containerPort: 8080
        name: http
---
apiVersion: v1
kind: Service
metadata:
  name: ratelimit
spec:
  selector:
    app: ratelimit
  ports:
    - name: grpc
      port: 8081
      targetPort: 8081
    - name: http
      port: 8080
      targetPort: 8080
EOF

# ── Backend echo-server ──────────────────────────────────────────────────────
kubectl apply -n "$NS" -f - <<'EOF'
apiVersion: apps/v1
kind: Deployment
metadata:
  name: echo-rl
spec:
  replicas: 1
  selector:
    matchLabels:
      app: echo-rl
  template:
    metadata:
      labels:
        app: echo-rl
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
  name: echo-rl
spec:
  selector:
    app: echo-rl
  ports:
    - port: 8080
      targetPort: 8080
EOF

# ── Envoy config (rate limit filter NOT wired to ratelimit service yet) ──────
kubectl apply -n "$NS" -f - <<'EOF'
apiVersion: v1
kind: ConfigMap
metadata:
  name: envoy-rl-config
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
                                cluster: echo_rl
                              # TODO: Add rate_limits actions here:
                              # rate_limits:
                              #   - actions:
                              #       - generic_key:
                              #           descriptor_value: "dojo_api"
                    http_filters:
                      # TODO: Add ratelimit filter BEFORE router:
                      # - name: envoy.filters.http.ratelimit
                      #   typed_config:
                      #     "@type": type.googleapis.com/envoy.extensions.filters.http.ratelimit.v3.RateLimit
                      #     domain: "dojo_domain"
                      #     failure_mode_deny: false
                      #     rate_limit_service:
                      #       grpc_service:
                      #         envoy_grpc:
                      #           cluster_name: ratelimit_cluster
                      #       transport_api_version: V3
                      - name: envoy.filters.http.router
                        typed_config:
                          "@type": type.googleapis.com/envoy.extensions.filters.http.router.v3.Router
      clusters:
        - name: echo_rl
          connect_timeout: 1s
          type: STRICT_DNS
          load_assignment:
            cluster_name: echo_rl
            endpoints:
              - lb_endpoints:
                  - endpoint:
                      address:
                        socket_address:
                          address: echo-rl
                          port_value: 8080
        # TODO: Add ratelimit_cluster:
        # - name: ratelimit_cluster
        #   type: STRICT_DNS
        #   connect_timeout: 1s
        #   http2_protocol_options: {}
        #   load_assignment:
        #     cluster_name: ratelimit_cluster
        #     endpoints:
        #       - lb_endpoints:
        #           - endpoint:
        #               address:
        #                 socket_address:
        #                   address: ratelimit
        #                   port_value: 8081
EOF

# ── Envoy deployment ─────────────────────────────────────────────────────────
kubectl apply -n "$NS" -f - <<'EOF'
apiVersion: apps/v1
kind: Deployment
metadata:
  name: envoy-rl
spec:
  replicas: 1
  selector:
    matchLabels:
      app: envoy-rl
  template:
    metadata:
      labels:
        app: envoy-rl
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
            name: envoy-rl-config
EOF

echo ""
kubectl rollout status -n "$NS" deployment/redis       --timeout=120s
kubectl rollout status -n "$NS" deployment/ratelimit   --timeout=120s
kubectl rollout status -n "$NS" deployment/echo-rl     --timeout=120s
kubectl rollout status -n "$NS" deployment/envoy-rl    --timeout=120s
echo ""
echo "Task: Edit envoy-rl-config ConfigMap — uncomment the ratelimit filter, route actions, and ratelimit_cluster."
echo "kubectl edit configmap -n $NS envoy-rl-config"
echo "kubectl rollout restart -n $NS deployment/envoy-rl"
echo ""
echo "Verify: bash courses/course-54-envoy-xds/challenges/03-rate-limit-service/verify.sh"
