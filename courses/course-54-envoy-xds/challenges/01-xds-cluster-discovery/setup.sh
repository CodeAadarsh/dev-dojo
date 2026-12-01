#!/usr/bin/env bash
# setup.sh for 01-xds-cluster-discovery
# Deploys Envoy with a static cluster config + a go-control-plane xDS server + a backend echo-server.
# Idempotent — safe to re-run.
set -euo pipefail

NS="dojo-envoy"
ECHO_IMAGE="hashicorp/http-echo:0.2.3"
ENVOY_IMAGE="envoyproxy/envoy:v1.30.1"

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

# ── xDS server (go-control-plane snapshot server) ───────────────────────────
# We use a minimal go-control-plane server compiled into the envoyproxy image
# that serves a hardcoded EDS assignment for "eds_cluster".
kubectl apply -n "$NS" -f - <<'EOF'
apiVersion: apps/v1
kind: Deployment
metadata:
  name: xds-server
spec:
  replicas: 1
  selector:
    matchLabels:
      app: xds-server
  template:
    metadata:
      labels:
        app: xds-server
    spec:
      serviceAccountName: default
      containers:
        - name: xds
          image: envoyproxy/go-control-plane:v0.12.0
          args:
            - --port=18000
            - --nodeID=envoy-node-1
          env:
            - name: POD_NAMESPACE
              valueFrom:
                fieldRef:
                  fieldPath: metadata.namespace
          ports:
            - containerPort: 18000
              name: xds-grpc
---
apiVersion: v1
kind: Service
metadata:
  name: xds-server
spec:
  selector:
    app: xds-server
  ports:
    - port: 18000
      targetPort: 18000
      name: xds-grpc
EOF

# ── Envoy bootstrap ConfigMap (STATIC cluster — learner converts to EDS) ────
kubectl apply -n "$NS" -f - <<'EOF'
apiVersion: v1
kind: ConfigMap
metadata:
  name: envoy-config
data:
  envoy.yaml: |
    node:
      id: "envoy-node-1"
      cluster: "dojo-envoy"
    admin:
      address:
        socket_address:
          address: 0.0.0.0
          port_value: 9901
    dynamic_resources:
      ads_config:
        api_type: GRPC
        transport_api_version: V3
        grpc_services:
          - envoy_grpc:
              cluster_name: xds_cluster
      cds_config:
        resource_api_version: V3
        ads: {}
      lds_config:
        resource_api_version: V3
        ads: {}
    static_resources:
      clusters:
        - name: xds_cluster
          type: STRICT_DNS
          connect_timeout: 5s
          http2_protocol_options: {}
          load_assignment:
            cluster_name: xds_cluster
            endpoints:
              - lb_endpoints:
                  - endpoint:
                      address:
                        socket_address:
                          address: xds-server
                          port_value: 18000
        # TODO: Convert this STATIC cluster to EDS.
        # Change type to EDS, remove load_assignment.endpoints,
        # add eds_cluster_config pointing to ads: {} as config_source.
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
                          address: echo-backend
                          port_value: 8080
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
              mountPath: /etc/envoy
      volumes:
        - name: envoy-config
          configMap:
            name: envoy-config
EOF

echo ""
echo "Setup complete. Waiting for pods..."
kubectl rollout status -n "$NS" deployment/echo-backend --timeout=120s
kubectl rollout status -n "$NS" deployment/xds-server   --timeout=120s
kubectl rollout status -n "$NS" deployment/envoy        --timeout=120s
echo ""
echo "Task: Edit the envoy-config ConfigMap in namespace $NS."
echo "  Change the 'eds_cluster' cluster from type: STATIC to type: EDS"
echo "  with an eds_cluster_config that uses ads: {} as config_source."
echo ""
echo "kubectl edit configmap -n $NS envoy-config"
echo ""
echo "After editing: kubectl rollout restart -n $NS deployment/envoy"
echo ""
echo "Verify: bash courses/course-54-envoy-xds/challenges/01-xds-cluster-discovery/verify.sh"
