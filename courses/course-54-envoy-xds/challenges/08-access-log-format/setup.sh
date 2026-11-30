#!/usr/bin/env bash
# setup.sh for 08-access-log-format
# Deploys Envoy with default access log format (no x-request-id logged).
# Learner must configure custom format, make a request with the magic x-request-id, and find the flag in logs.
# Idempotent — safe to re-run.
set -euo pipefail

NS="dojo-envoy"

kubectl create namespace "$NS" --dry-run=client -o yaml | kubectl apply -f -

# ── Backend ──────────────────────────────────────────────────────────────────
kubectl apply -n "$NS" -f - <<'EOF'
apiVersion: apps/v1
kind: Deployment
metadata:
  name: echo-alog
spec:
  replicas: 1
  selector:
    matchLabels:
      app: echo-alog
  template:
    metadata:
      labels:
        app: echo-alog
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
  name: echo-alog
spec:
  selector:
    app: echo-alog
  ports:
    - port: 8080
      targetPort: 8080
EOF

# ── Envoy config with DEFAULT access log (no x-request-id in log format) ────
kubectl apply -n "$NS" -f - <<'EOF'
apiVersion: v1
kind: ConfigMap
metadata:
  name: envoy-alog-config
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
                    # TODO: Add access_log block with format_string that includes %REQ(x-request-id)%
                    # access_log:
                    #   - name: envoy.access_loggers.stdout
                    #     typed_config:
                    #       "@type": type.googleapis.com/envoy.extensions.access_loggers.stream.v3.StdoutAccessLog
                    #       log_format:
                    #         text_format_source:
                    #           inline_string: "[ACCESS] %START_TIME% %REQ(:METHOD)% %REQ(X-ENVOY-ORIGINAL-PATH?:PATH)% %PROTOCOL% %RESPONSE_CODE% req-id=%REQ(x-request-id)%\n"
                    route_config:
                      name: local_route
                      virtual_hosts:
                        - name: local
                          domains: ["*"]
                          routes:
                            - match:
                                prefix: "/"
                              route:
                                cluster: echo_alog
                    http_filters:
                      - name: envoy.filters.http.router
                        typed_config:
                          "@type": type.googleapis.com/envoy.extensions.filters.http.router.v3.Router
      clusters:
        - name: echo_alog
          connect_timeout: 1s
          type: STRICT_DNS
          load_assignment:
            cluster_name: echo_alog
            endpoints:
              - lb_endpoints:
                  - endpoint:
                      address:
                        socket_address:
                          address: echo-alog
                          port_value: 8080
EOF

# ── Envoy deployment ─────────────────────────────────────────────────────────
kubectl apply -n "$NS" -f - <<'EOF'
apiVersion: apps/v1
kind: Deployment
metadata:
  name: envoy-alog
spec:
  replicas: 1
  selector:
    matchLabels:
      app: envoy-alog
  template:
    metadata:
      labels:
        app: envoy-alog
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
            name: envoy-alog-config
EOF

echo ""
kubectl rollout status -n "$NS" deployment/echo-alog  --timeout=120s
kubectl rollout status -n "$NS" deployment/envoy-alog --timeout=120s
echo ""
echo "Task: Edit envoy-alog-config — uncomment the access_log block."
echo "kubectl edit configmap -n $NS envoy-alog-config"
echo "kubectl rollout restart -n $NS deployment/envoy-alog"
echo ""
echo "Then make a request with the magic x-request-id:"
echo "ENVOY_POD=\$(kubectl get pod -n $NS -l app=envoy-alog -o jsonpath='{.items[0].metadata.name}')"
echo "kubectl exec -n $NS \$ENVOY_POD -- wget -qO- --header='x-request-id: KUBE{access_log_xrequest_id_in_line}' localhost:10000/"
echo ""
echo "Then search the logs:"
echo "kubectl logs -n $NS deploy/envoy-alog | grep 'ACCESS'"
