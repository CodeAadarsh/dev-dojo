#!/usr/bin/env bash
set -euo pipefail

NAMESPACE="dojo-sre-loki"
WORK_DIR="$HOME/.kube-dojo-work/sre-interview/07-incident-runbook"

echo "==> Setting up: Incident Runbook — Loki PVC Fix"

kubectl create namespace "$NAMESPACE" --dry-run=client -o yaml | kubectl apply -f -

mkdir -p "$WORK_DIR"

# Deploy Loki WITHOUT creating the required PVC (the bug)
# Loki will be stuck in Pending because the PVC doesn't exist
kubectl apply -f - << 'EOF'
apiVersion: apps/v1
kind: StatefulSet
metadata:
  name: loki
  namespace: dojo-sre-loki
  labels:
    app: loki
    app.kubernetes.io/name: loki
spec:
  replicas: 1
  selector:
    matchLabels:
      app: loki
  serviceName: loki
  template:
    metadata:
      labels:
        app: loki
        app.kubernetes.io/name: loki
    spec:
      containers:
      - name: loki
        image: grafana/loki:3.3.2
        args:
        - -config.file=/etc/loki/local-config.yaml
        - -target=all
        ports:
        - containerPort: 3100
          name: http-metrics
        volumeMounts:
        - name: loki-storage
          mountPath: /loki
      volumes:
      - name: loki-storage
        persistentVolumeClaim:
          claimName: loki-storage
EOF

kubectl apply -f - << 'EOF'
apiVersion: v1
kind: Service
metadata:
  name: loki
  namespace: dojo-sre-loki
  labels:
    app: loki
spec:
  selector:
    app: loki
  ports:
  - port: 3100
    targetPort: 3100
    name: http-metrics
EOF

# Challenge reward ConfigMap
FLAG_B64=$(printf '%s' 'KUBE{loki_pvc_bound_runbook_complete}' | base64)
kubectl apply -f - << EOF
apiVersion: v1
kind: ConfigMap
metadata:
  name: loki-challenge-reward
  namespace: dojo-sre-loki
data:
  flag_b64: "${FLAG_B64}"
EOF

echo ""
echo "==> Setup complete. Loki is broken. You need to fix it."
echo "    Namespace: $NAMESPACE"
echo ""
echo "    Start your diagnosis:"
echo "    kubectl get pods -n $NAMESPACE"
echo "    kubectl describe pod -n $NAMESPACE"
echo "    kubectl get pvc -n $NAMESPACE"
echo "    kubectl get events -n $NAMESPACE --sort-by=.lastTimestamp"
echo ""
echo "    After fixing, write your runbook to: $WORK_DIR/runbook.md"
echo "    Then run: bash verify.sh"
