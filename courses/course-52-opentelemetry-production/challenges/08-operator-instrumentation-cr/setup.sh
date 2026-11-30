#!/usr/bin/env bash
set -euo pipefail

NAMESPACE="dojo-otel"

echo "==> Setting up: OTel Operator Instrumentation CR"

kubectl create namespace "$NAMESPACE" --dry-run=client -o yaml | kubectl apply -f -

# A Node.js deployment WITHOUT OTel instrumentation
# The learner must create an Instrumentation CR and annotate this deployment
kubectl apply -f - << 'EOF'
apiVersion: apps/v1
kind: Deployment
metadata:
  name: nodejs-cart-service
  namespace: dojo-otel
  labels:
    app: nodejs-cart-service
    challenge: operator-instrumentation-cr
spec:
  replicas: 1
  selector:
    matchLabels:
      app: nodejs-cart-service
  template:
    metadata:
      labels:
        app: nodejs-cart-service
        challenge: operator-instrumentation-cr
      # NOTE: No annotation for OTel injection — learner must add it
    spec:
      containers:
      - name: nodejs-cart-service
        image: node:20-alpine
        command: ["sh", "-c"]
        args:
          - |
            echo "Node.js Cart Service starting..."
            echo "NODE_OPTIONS: ${NODE_OPTIONS:-NOT_SET}"
            echo "OTEL_SERVICE_NAME: ${OTEL_SERVICE_NAME:-NOT_SET}"
            echo "OTEL_EXPORTER_OTLP_ENDPOINT: ${OTEL_EXPORTER_OTLP_ENDPOINT:-NOT_SET}"
            while true; do sleep 60; done
        resources:
          requests:
            memory: "64Mi"
            cpu: "50m"
          limits:
            memory: "128Mi"
            cpu: "100m"
EOF

echo ""
echo "==> Setup complete."
echo ""
echo "    Deployment 'nodejs-cart-service' is running WITHOUT OTel instrumentation."
echo ""
echo "    YOUR TASK:"
echo "    1. Create an Instrumentation CR in namespace $NAMESPACE with:"
echo "       - OTEL_SERVICE_NAME: 'cart-service'"
echo "       - OTEL_EXPORTER_OTLP_ENDPOINT: 'http://otel-collector-svc:4317'"
echo "       - nodejs spec with the auto-instrumentation image"
echo ""
echo "    2. Annotate the Deployment to trigger Node.js injection:"
echo "       annotation: instrumentation.opentelemetry.io/inject-nodejs: 'true'"
echo ""
echo "    3. Wait for pod restart and run verify.sh"
echo ""
echo "    NOTE: The OTel Operator must be installed in the cluster."
echo "    If not installed:"
echo "    kubectl apply -f https://github.com/open-telemetry/opentelemetry-operator/releases/download/v0.102.0/opentelemetry-operator.yaml"