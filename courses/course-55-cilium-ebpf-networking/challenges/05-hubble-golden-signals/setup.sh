#!/usr/bin/env bash
set -euo pipefail

NAMESPACE="dojo-cilium"

echo "==> Setting up: Hubble Metrics for Golden Signals"

kubectl create namespace "$NAMESPACE" --dry-run=client -o yaml | kubectl apply -f -

# Ensure the cilium-config ConfigMap has a hubble-metrics key (empty initially)
# In a real Cilium install this already exists; we patch it to add the key if missing
CURRENT_METRICS=$(kubectl get configmap cilium-config -n kube-system \
  -o jsonpath='{.data.hubble-metrics}' 2>/dev/null || echo "")

if [ -z "$CURRENT_METRICS" ]; then
  echo "==> Adding empty hubble-metrics key to cilium-config..."
  kubectl patch configmap cilium-config -n kube-system \
    --type merge \
    -p '{"data": {"hubble-metrics": ""}}'
fi

# Deploy a simple HTTP service to generate traffic for testing
kubectl apply -f - << 'EOF'
apiVersion: apps/v1
kind: Deployment
metadata:
  name: metrics-backend
  namespace: dojo-cilium
  labels:
    app: metrics-backend
spec:
  replicas: 1
  selector:
    matchLabels:
      app: metrics-backend
  template:
    metadata:
      labels:
        app: metrics-backend
    spec:
      containers:
      - name: nginx
        image: nginx:1.27.3-alpine
        ports:
        - containerPort: 80
EOF

kubectl apply -f - << 'EOF'
apiVersion: v1
kind: Service
metadata:
  name: metrics-backend
  namespace: dojo-cilium
spec:
  selector:
    app: metrics-backend
  ports:
  - port: 80
    targetPort: 80
EOF

kubectl rollout status deployment/metrics-backend -n "$NAMESPACE" --timeout=120s

echo ""
echo "==> Setup complete."
echo ""
echo "    Current hubble-metrics in cilium-config:"
kubectl get configmap cilium-config -n kube-system -o jsonpath='{.data.hubble-metrics}'
echo ""
echo ""
echo "    Your task: edit cilium-config to set hubble-metrics to include:"
echo "      dns:query;ignoreAAAA"
echo "      drop:sourceContext=pod-short;destinationContext=pod-short"
echo "      http:sourceContext=workload-name;destinationContext=workload-name;labelsContext=source_namespace,destination_namespace"
echo "      httpV2:exemplars=true;labelsContext=source_ip,source_namespace,source_workload,destination_ip,destination_namespace,destination_workload,traffic_direction"
echo ""
echo "    Then run: bash verify.sh"
