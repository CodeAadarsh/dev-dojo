#!/usr/bin/env bash
set -euo pipefail

NAMESPACE="dojo-otel"
WORK_DIR="${HOME}/.kube-dojo-work/opentelemetry-production/01-trace-propagation-gap"

echo "==> Setting up: Trace Propagation Gap"

kubectl create namespace "$NAMESPACE" --dry-run=client -o yaml | kubectl apply -f -

mkdir -p "$WORK_DIR"

# ConfigMap controlling which headers the proxy forwards.
# The 'traceparent' header is intentionally missing — this is what the learner must fix.
kubectl apply -f - << 'EOF'
apiVersion: v1
kind: ConfigMap
metadata:
  name: proxy-header-config
  namespace: dojo-otel
  labels:
    challenge: trace-propagation-gap
data:
  forwarded_headers: |
    x-request-id
    content-type
    accept
    authorization
EOF

# Frontend service: generates a fake trace and injects traceparent into outbound requests
# ONLY when proxy-header-config includes 'traceparent'
kubectl apply -f - << 'EOF'
apiVersion: v1
kind: ConfigMap
metadata:
  name: frontend-app
  namespace: dojo-otel
data:
  app.sh: |
    #!/usr/bin/env sh
    set -eu
    # Generate a valid W3C traceparent
    TRACE_ID=$(cat /dev/urandom | tr -dc 'a-f0-9' | head -c 32)
    SPAN_ID=$(cat /dev/urandom | tr -dc 'a-f0-9' | head -c 16)
    TRACEPARENT="00-${TRACE_ID}-${SPAN_ID}-01"
    echo "Generated traceparent: $TRACEPARENT"

    # Read which headers are configured to be forwarded
    HEADERS_FILE="/config/forwarded_headers"
    FORWARD_TRACE="false"
    while IFS= read -r line; do
      if [ "$line" = "traceparent" ]; then
        FORWARD_TRACE="true"
      fi
    done < "$HEADERS_FILE"

    # Write our trace ID to a shared volume so the verifier can check it
    echo "$TRACE_ID" > /shared/frontend-trace-id

    if [ "$FORWARD_TRACE" = "true" ]; then
      echo "Forwarding traceparent to backend..."
      # Simulate calling backend with traceparent header
      wget -q --header="traceparent: $TRACEPARENT" \
           --header="x-request-id: req-$(date +%s)" \
           -O /dev/null \
           "http://backend-svc:8080/process" 2>/dev/null || true
      echo "PROPAGATED" > /shared/propagation-status
    else
      echo "NOT forwarding traceparent (header not in forwarded_headers config)"
      wget -q --header="x-request-id: req-$(date +%s)" \
           -O /dev/null \
           "http://backend-svc:8080/process" 2>/dev/null || true
      echo "NOT_PROPAGATED" > /shared/propagation-status
    fi
    # Loop so the sidecar verifier can read the results
    echo "Frontend loop running. Check /shared/ for results."
    while true; do sleep 30; done
EOF

kubectl apply -f - << 'EOF'
apiVersion: v1
kind: ConfigMap
metadata:
  name: backend-app
  namespace: dojo-otel
data:
  server.sh: |
    #!/usr/bin/env sh
    set -eu
    # Minimal HTTP server using netcat
    # Reads traceparent header and writes it to /shared/backend-trace-id
    while true; do
      {
        REQUEST=$(nc -l -p 8080 -q 1)
        TRACEPARENT_LINE=$(echo "$REQUEST" | grep -i "traceparent:" | head -1 || true)
        if [ -n "$TRACEPARENT_LINE" ]; then
          TRACE_ID=$(echo "$TRACEPARENT_LINE" | sed 's/.*traceparent: 00-//I' | cut -d'-' -f1 | tr -d ' \r\n')
          echo "$TRACE_ID" > /shared/backend-trace-id
        else
          echo "missing" > /shared/backend-trace-id
        fi
        echo -e "HTTP/1.1 200 OK\r\nContent-Length: 2\r\n\r\nOK"
      } 2>/dev/null || true
    done
EOF

# ServiceAccount + RBAC so the verifier-sidecar can patch ConfigMaps in-cluster
kubectl apply -f - << 'EOF'
apiVersion: v1
kind: ServiceAccount
metadata:
  name: trace-propagation-verifier
  namespace: dojo-otel
---
apiVersion: rbac.authorization.k8s.io/v1
kind: Role
metadata:
  name: trace-propagation-verifier
  namespace: dojo-otel
rules:
- apiGroups: [""]
  resources: ["configmaps"]
  verbs: ["get", "patch"]
---
apiVersion: rbac.authorization.k8s.io/v1
kind: RoleBinding
metadata:
  name: trace-propagation-verifier
  namespace: dojo-otel
subjects:
- kind: ServiceAccount
  name: trace-propagation-verifier
  namespace: dojo-otel
roleRef:
  kind: Role
  name: trace-propagation-verifier
  apiGroup: rbac.authorization.k8s.io
EOF

# Shared volume PVC-like via emptyDir through a bridge pod
kubectl apply -f - << 'EOF'
apiVersion: v1
kind: Pod
metadata:
  name: trace-scenario
  namespace: dojo-otel
  labels:
    challenge: trace-propagation-gap
    app: trace-scenario
spec:
  restartPolicy: Always
  serviceAccountName: trace-propagation-verifier
  initContainers:
  - name: wait-for-config
    image: busybox:1.36.1
    command: ["sh", "-c", "sleep 2"]
  containers:
  - name: frontend
    image: busybox:1.36.1
    command: ["sh", "/app/app.sh"]
    volumeMounts:
    - name: app-scripts
      mountPath: /app
      subPath: app.sh
    - name: shared-data
      mountPath: /shared
    - name: proxy-config
      mountPath: /config
  - name: backend
    image: busybox:1.36.1
    command: ["sh", "/app/server.sh"]
    volumeMounts:
    - name: backend-scripts
      mountPath: /app
      subPath: server.sh
    - name: shared-data
      mountPath: /shared
  - name: verifier-sidecar
    image: alpine/k8s:1.30.4
    command:
    - sh
    - -c
    - |
      echo "Verifier sidecar: watching /shared for trace correlation..."
      while true; do
        sleep 10
        FRONTEND_ID=""
        BACKEND_ID=""
        STATUS=""
        [ -f /shared/frontend-trace-id ] && FRONTEND_ID=$(cat /shared/frontend-trace-id | tr -d '\n\r ')
        [ -f /shared/backend-trace-id ] && BACKEND_ID=$(cat /shared/backend-trace-id | tr -d '\n\r ')
        [ -f /shared/propagation-status ] && STATUS=$(cat /shared/propagation-status | tr -d '\n\r ')
        kubectl patch configmap trace-verification-result -n dojo-otel \
          --patch "{\"data\":{\"frontend_trace_id\":\"${FRONTEND_ID}\",\"backend_trace_id\":\"${BACKEND_ID}\",\"propagation_status\":\"${STATUS}\"}}" \
          2>/dev/null || true
      done
    volumeMounts:
    - name: shared-data
      mountPath: /shared
  volumes:
  - name: app-scripts
    configMap:
      name: frontend-app
      defaultMode: 0755
  - name: backend-scripts
    configMap:
      name: backend-app
      defaultMode: 0755
  - name: proxy-config
    configMap:
      name: proxy-header-config
  - name: shared-data
    emptyDir: {}
EOF

# Service for backend
kubectl apply -f - << 'EOF'
apiVersion: v1
kind: Service
metadata:
  name: backend-svc
  namespace: dojo-otel
spec:
  selector:
    app: trace-scenario
  ports:
  - port: 8080
    targetPort: 8080
EOF

# The ConfigMap that the verifier sidecar writes to, and verify.sh reads from
kubectl apply -f - << 'EOF'
apiVersion: v1
kind: ConfigMap
metadata:
  name: trace-verification-result
  namespace: dojo-otel
  labels:
    challenge: trace-propagation-gap
data:
  frontend_trace_id: "pending"
  backend_trace_id: "pending"
  propagation_status: "pending"
EOF

echo ""
echo "==> Setup complete."
echo ""
echo "    The scenario is running in namespace: $NAMESPACE"
echo ""
echo "    THE PROBLEM:"
echo "    The 'proxy-header-config' ConfigMap does not include 'traceparent' in its"
echo "    forwarded_headers list. The frontend generates a trace ID but does not"
echo "    forward the traceparent header to the backend."
echo ""
echo "    YOUR TASK:"
echo "    Edit the proxy-header-config ConfigMap to add 'traceparent' to the"
echo "    forwarded_headers list. The frontend pod reads this config and will start"
echo "    forwarding the W3C traceparent header on its next iteration (~30s)."
echo ""
echo "    After fixing:"
echo "    kubectl edit configmap proxy-header-config -n dojo-otel"
echo "    # Add 'traceparent' to the forwarded_headers data field"
echo ""
echo "    Wait ~60s then run verify.sh"