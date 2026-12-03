#!/usr/bin/env bash
# setup.sh for 01-xds-cluster-discovery
# Deploys Envoy with a STATIC cluster config + a pre-mounted file-based EDS snapshot + a backend echo-server.
# Learner converts eds_cluster from STATIC to EDS using the mounted endpoint file.
# Idempotent — safe to re-run.
set -euo pipefail

NS="dojo-envoy"

kubectl create namespace "$NS" --dry-run=client -o yaml | kubectl apply -f -

# ── Backend echo-server ──────────────────────────────────────────────────────
kubectl apply -n "$NS" -f - <<'EOF'
apiVersion: apps/v1
kind: Deployment
metadata:
  name: echo-backend
spec:
  replicas: 1
  selector:
    matchLabels:
      app: echo-backend
  template:
    metadata:
      labels:
        app: echo-backend
    spec:
      containers:
        - name: echo
          image: hashicorp/http-echo:0.2.3
          args: ["-text=hello-from-backend", "-listen=:8080"]
          ports:
            - containerPort: 8080
---
apiVersion: v1
kind: Service
metadata:
  name: echo-backend
spec:
  selector:
    app: echo-backend
  ports:
    - port: 8080
      targetPort: 8080
EOF

# ── EDS endpoint snapshot (file-based ClusterLoadAssignment) ─────────────────
# Envoy reads this file once eds_cluster is converted to type: EDS.
# The file is pre-mounted at /etc/envoy/eds.yaml inside the Envoy pod.
kubectl apply -n "$NS" -f - <<'EOF'
apiVersion: v1
kind: ConfigMap
metadata:
  name: envoy-eds-data
data:
  eds.yaml: |
    resources:
      - "@type": type.googleapis.com/envoy.config.endpoint.v3.ClusterLoadAssignment
        cluster_name: eds_cluster
        endpoints:
          - lb_endpoints:
              - endpoint:
                  address:
                    socket_address:
                      address: echo-backend
                      port_value: 8080
EOF

# ── Envoy bootstrap ConfigMap (STATIC cluster pointing nowhere — learner converts to EDS) ──
kubectl apply -n "$NS" -f - <<'EOF'
apiVersion: v1
kind: ConfigMap
metadata:
  name: envoy-config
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
                                cluster: eds_cluster
                    http_filters:
                      - name: envoy.filters.http.router
                        typed_config:
                          "@type": type.googleapis.com/envoy.extensions.filters.http.router.v3.Router
      clusters:
        # TODO: Convert this STATIC cluster to EDS.
        # Remove load_assignment, change type to EDS, and add:
        #   eds_cluster_config:
        #     eds_config:
        #       path_config_source:
        #         path: /etc/envoy/eds.yaml
        # The EDS endpoint file is already mounted at /etc/envoy/eds.yaml.
        - name: eds_cluster
          type: STATIC
          connect_timeout: 1s
          load_assignment:
            cluster_name: eds_cluster
            endpoints:
              - lb_endpoints:
                  - endpoint:
                      address:
                        socket_address:
                          address: 127.0.0.1
                          port_value: 1
EOF

# ── Envoy Deployment ─────────────────────────────────────────────────────────
kubectl apply -n "$NS" -f - <<'EOF'
apiVersion: apps/v1
kind: Deployment
metadata:
  name: envoy
spec:
  replicas: 1
  selector:
    matchLabels:
      app: envoy
  template:
    metadata:
      labels:
        app: envoy
    spec:
      containers:
        - name: envoy
          image: envoyproxy/envoy:v1.30.1
          args:
            - -c
            - /etc/envoy/envoy.yaml
            - --log-level
            - info
          ports:
            - containerPort: 10000
              name: http
            - containerPort: 9901
              name: admin
          volumeMounts:
            - name: envoy-config
              mountPath: /etc/envoy/envoy.yaml
              subPath: envoy.yaml
            - name: envoy-eds-data
              mountPath: /etc/envoy/eds.yaml
              subPath: eds.yaml
      volumes:
        - name: envoy-config
          configMap:
            name: envoy-config
        - name: envoy-eds-data
          configMap:
            name: envoy-eds-data
EOF

echo ""
echo "Setup complete. Waiting for pods..."
kubectl rollout status -n "$NS" deployment/echo-backend --timeout=120s
kubectl rollout status -n "$NS" deployment/envoy        --timeout=120s
echo ""
echo "Task: Edit the envoy-config ConfigMap in namespace $NS."
echo "  Change 'eds_cluster' from type: STATIC to type: EDS."
echo "  The EDS endpoint file is already mounted at /etc/envoy/eds.yaml."
echo ""
echo "Example replacement for eds_cluster:"
echo "  - name: eds_cluster"
echo "    type: EDS"
echo "    connect_timeout: 1s"
echo "    eds_cluster_config:"
echo "      eds_config:"
echo "        path_config_source:"
echo "          path: /etc/envoy/eds.yaml"
echo ""
echo "kubectl edit configmap -n $NS envoy-config"
echo ""
echo "After editing: kubectl rollout restart -n $NS deployment/envoy"
echo ""
echo "Verify: bash courses/course-54-envoy-xds/challenges/01-xds-cluster-discovery/verify.sh"
