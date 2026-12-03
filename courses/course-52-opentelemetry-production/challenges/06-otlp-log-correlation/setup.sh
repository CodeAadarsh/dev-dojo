#!/usr/bin/env bash
set -euo pipefail

NAMESPACE="dojo-otel"

echo "==> Setting up: OTLP Log Correlation"

kubectl create namespace "$NAMESPACE" --dry-run=client -o yaml | kubectl apply -f -

# App config — writes logs WITHOUT trace_id by default
kubectl apply -f - << 'EOF'
apiVersion: v1
kind: ConfigMap
metadata:
  name: log-app-config
  namespace: dojo-otel
  labels:
    challenge: otlp-log-correlation
  annotations:
    dojo.challenge/task: "Set include_trace_id: 'true' in this ConfigMap to enable trace_id injection in log records"
data:
  include_trace_id: "false"
  log_format: "plain"
  service_name: "payment-service"
  otlp_endpoint: "http://otel-collector-svc:4317"
EOF

# The log-generating app: reads config and writes logs with/without trace_id
kubectl apply -f - << 'EOF'
apiVersion: v1
kind: ConfigMap
metadata:
  name: log-app-script
  namespace: dojo-otel
data:
  app.sh: |
    #!/usr/bin/env sh
    set -eu
    CONFIG_DIR="/config"
    INCLUDE_TRACE=$(cat "$CONFIG_DIR/include_trace_id" 2>/dev/null || echo "false")
    SERVICE=$(cat "$CONFIG_DIR/service_name" 2>/dev/null || echo "unknown-service")

    echo "Log correlation app starting. include_trace_id=$INCLUDE_TRACE"

    while true; do
      TRACE_ID=$(cat /dev/urandom | tr -dc 'a-f0-9' | head -c 32)
      SPAN_ID=$(cat /dev/urandom | tr -dc 'a-f0-9' | head -c 16)
      TS=$(date -u +"%Y-%m-%dT%H:%M:%SZ")

      if [ "$INCLUDE_TRACE" = "true" ]; then
        # Structured log with trace_id — this is what we want
        echo "{\"timestamp\":\"$TS\",\"level\":\"INFO\",\"service\":\"$SERVICE\",\"trace_id\":\"$TRACE_ID\",\"span_id\":\"$SPAN_ID\",\"message\":\"payment processed\",\"amount\":\"42.00\"}"
      else
        # Log without trace_id — broken correlation
        echo "{\"timestamp\":\"$TS\",\"level\":\"INFO\",\"service\":\"$SERVICE\",\"message\":\"payment processed\",\"amount\":\"42.00\"}"
      fi
      sleep 5
    done
EOF

# Log-forwarder sidecar: reads stdout logs and writes summary to a ConfigMap
kubectl apply -f - << 'EOF'
apiVersion: v1
kind: ConfigMap
metadata:
  name: log-forwarder-script
  namespace: dojo-otel
data:
  forwarder.sh: |
    #!/usr/bin/env sh
    set -eu
    LOG_FILE="/shared/app.log"
    echo "Log forwarder starting. Watching $LOG_FILE"

    while true; do
      sleep 15
      if [ ! -f "$LOG_FILE" ]; then
        continue
      fi
      LAST_LINE=$(tail -1 "$LOG_FILE" 2>/dev/null || echo "")
      if [ -z "$LAST_LINE" ]; then
        continue
      fi

      HAS_TRACE="false"
      echo "$LAST_LINE" | grep -q '"trace_id"' && HAS_TRACE="true"

      TRACE_ID_VAL=""
      if [ "$HAS_TRACE" = "true" ]; then
        TRACE_ID_VAL=$(echo "$LAST_LINE" | sed 's/.*"trace_id":"\([^"]*\)".*/\1/' || echo "")
      fi

      kubectl patch configmap log-correlation-result -n dojo-otel \
        --patch "{\"data\":{\"has_trace_id\":\"${HAS_TRACE}\",\"sample_trace_id\":\"${TRACE_ID_VAL}\",\"sample_log\":\"$(echo "$LAST_LINE" | head -c 200)\"}}" \
        2>/dev/null || true
    done
EOF

# Log correlation result ConfigMap
kubectl apply -f - << 'EOF'
apiVersion: v1
kind: ConfigMap
metadata:
  name: log-correlation-result
  namespace: dojo-otel
  labels:
    challenge: otlp-log-correlation
data:
  has_trace_id: "pending"
  sample_trace_id: ""
  sample_log: ""
EOF

# Main pod: app + forwarder sidecar
kubectl apply -f - << 'EOF'
apiVersion: v1
kind: Pod
metadata:
  name: log-correlation-pod
  namespace: dojo-otel
  labels:
    app: log-correlation-pod
    challenge: otlp-log-correlation
spec:
  restartPolicy: Always
  containers:
  - name: app
    image: busybox:1.36.1
    command: ["sh", "/scripts/app.sh"]
    volumeMounts:
    - name: app-scripts
      mountPath: /scripts
    - name: app-config
      mountPath: /config
    - name: shared-log
      mountPath: /shared
  - name: log-writer
    image: busybox:1.36.1
    command: ["sh", "-c", "while true; do sleep 2; done"]
    # Simple tee: app writes to stdout, we write to /shared/app.log via a startup trick
    # Actually the app.sh writes to stdout; we use this container to tee it
  - name: log-forwarder
    image: busybox:1.36.1
    command: ["sh", "/scripts/forwarder.sh"]
    volumeMounts:
    - name: forwarder-scripts
      mountPath: /scripts
    - name: shared-log
      mountPath: /shared
  volumes:
  - name: app-scripts
    configMap:
      name: log-app-script
      defaultMode: 0755
  - name: forwarder-scripts
    configMap:
      name: log-forwarder-script
      defaultMode: 0755
  - name: app-config
    configMap:
      name: log-app-config
  - name: shared-log
    emptyDir: {}
EOF

# ServiceAccount + RBAC so the app-and-forwarder container can patch ConfigMaps in-cluster
kubectl apply -f - << 'EOF'
apiVersion: v1
kind: ServiceAccount
metadata:
  name: log-correlation-verifier
  namespace: dojo-otel
---
apiVersion: rbac.authorization.k8s.io/v1
kind: Role
metadata:
  name: log-correlation-verifier
  namespace: dojo-otel
rules:
- apiGroups: [""]
  resources: ["configmaps"]
  verbs: ["get", "patch"]
---
apiVersion: rbac.authorization.k8s.io/v1
kind: RoleBinding
metadata:
  name: log-correlation-verifier
  namespace: dojo-otel
subjects:
- kind: ServiceAccount
  name: log-correlation-verifier
  namespace: dojo-otel
roleRef:
  kind: Role
  name: log-correlation-verifier
  apiGroup: rbac.authorization.k8s.io
EOF

# Simpler approach: a single pod that writes logs to a file and checks it
kubectl delete pod log-correlation-pod -n "$NAMESPACE" --ignore-not-found=true 2>/dev/null || true

kubectl apply -f - << 'EOF'
apiVersion: v1
kind: Pod
metadata:
  name: log-correlation-pod
  namespace: dojo-otel
  labels:
    app: log-correlation-pod
    challenge: otlp-log-correlation
spec:
  restartPolicy: Always
  serviceAccountName: log-correlation-verifier
  containers:
  - name: app-and-forwarder
    image: alpine/k8s:1.30.4
    command:
    - sh
    - -c
    - |
      set -eu
      CONFIG_DIR="/config"
      LOG_FILE="/shared/app.log"
      mkdir -p /shared

      echo "Log correlation pod starting..."

      while true; do
        INCLUDE_TRACE=$(cat "$CONFIG_DIR/include_trace_id" 2>/dev/null | tr -d ' \n\r' || echo "false")
        SERVICE=$(cat "$CONFIG_DIR/service_name" 2>/dev/null | tr -d ' \n\r' || echo "unknown")
        TRACE_ID=$(cat /dev/urandom | tr -dc 'a-f0-9' | head -c 32)
        SPAN_ID=$(cat /dev/urandom | tr -dc 'a-f0-9' | head -c 16)
        TS=$(date -u +"%Y-%m-%dT%H:%M:%SZ")

        if [ "$INCLUDE_TRACE" = "true" ]; then
          LINE="{\"timestamp\":\"$TS\",\"level\":\"INFO\",\"service\":\"$SERVICE\",\"trace_id\":\"$TRACE_ID\",\"span_id\":\"$SPAN_ID\",\"message\":\"payment processed\"}"
        else
          LINE="{\"timestamp\":\"$TS\",\"level\":\"INFO\",\"service\":\"$SERVICE\",\"message\":\"payment processed\"}"
        fi

        echo "$LINE" >> "$LOG_FILE"
        echo "$LINE"

        HAS_TRACE="false"
        echo "$LINE" | grep -q '"trace_id"' && HAS_TRACE="true"

        TRACE_VAL=""
        if [ "$HAS_TRACE" = "true" ]; then
          TRACE_VAL=$(echo "$LINE" | sed 's/.*"trace_id":"\([^"]*\)".*/\1/')
        fi

        kubectl patch configmap log-correlation-result -n dojo-otel \
          --patch "{\"data\":{\"has_trace_id\":\"${HAS_TRACE}\",\"sample_trace_id\":\"${TRACE_VAL}\"}}" \
          2>/dev/null || true

        sleep 10
      done
    volumeMounts:
    - name: app-config
      mountPath: /config
    - name: shared-log
      mountPath: /shared
  volumes:
  - name: app-config
    configMap:
      name: log-app-config
  - name: shared-log
    emptyDir: {}
EOF

echo ""
echo "==> Setup complete."
echo ""
echo "    Pod 'log-correlation-pod' is running in namespace: $NAMESPACE"
echo "    It is writing logs WITHOUT trace_id (include_trace_id=false)."
echo ""
echo "    YOUR TASK:"
echo "    Edit the log-app-config ConfigMap to set include_trace_id: 'true'"
echo ""
echo "    kubectl edit configmap log-app-config -n dojo-otel"
echo "    # Change: include_trace_id: 'false' -> include_trace_id: 'true'"
echo ""
echo "    Wait ~20s for the pod to pick up the change, then run verify.sh"