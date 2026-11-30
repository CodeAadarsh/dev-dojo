#!/usr/bin/env bash
set -euo pipefail

NAMESPACE="dojo-otel"

echo "==> Setting up: Auto-Instrument Java with OTel Operator"

kubectl create namespace "$NAMESPACE" --dry-run=client -o yaml | kubectl apply -f -

# Deploy a Java Spring Boot simulation pod WITHOUT instrumentation
# Uses a lightweight JRE image to simulate a Java service
kubectl apply -f - << 'EOF'
apiVersion: apps/v1
kind: Deployment
metadata:
  name: java-order-service
  namespace: dojo-otel
  labels:
    app: java-order-service
    challenge: auto-instrument-java
spec:
  replicas: 1
  selector:
    matchLabels:
      app: java-order-service
  template:
    metadata:
      labels:
        app: java-order-service
        challenge: auto-instrument-java
      # NOTE: No OTel injection annotation — the learner must add it
    spec:
      containers:
      - name: java-order-service
        image: eclipse-temurin:21-jre-alpine
        command: ["sh", "-c"]
        args:
          - |
            echo "Java Order Service starting..."
            echo "JAVA_TOOL_OPTIONS: ${JAVA_TOOL_OPTIONS:-NOT_SET}"
            echo "OTEL_SERVICE_NAME: ${OTEL_SERVICE_NAME:-NOT_SET}"
            echo "OTEL_EXPORTER_OTLP_ENDPOINT: ${OTEL_EXPORTER_OTLP_ENDPOINT:-NOT_SET}"
            # Keep running so learner can inspect env vars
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
echo "    Pod 'java-order-service' is running WITHOUT OTel instrumentation."
echo ""
echo "    YOUR TASK:"
echo "    1. Create an Instrumentation CR in namespace $NAMESPACE:"
echo ""
echo "       kubectl apply -f - << 'ENDCR'"
echo "       apiVersion: opentelemetry.io/v1alpha1"
echo "       kind: Instrumentation"
echo "       metadata:"
echo "         name: java-instrumentation"
echo "         namespace: dojo-otel"
echo "       spec:"
echo "         exporter:"
echo "           endpoint: http://otel-collector-svc:4317"
echo "         propagators: [tracecontext, baggage]"
echo "         java:"
echo "           image: ghcr.io/open-telemetry/opentelemetry-operator/autoinstrumentation-java:1.33.3"
echo "       ENDCR"
echo ""
echo "    2. Annotate the Deployment to trigger injection:"
echo "       kubectl patch deployment java-order-service -n dojo-otel \\"
echo "         -p '{\"spec\":{\"template\":{\"metadata\":{\"annotations\":{\"instrumentation.opentelemetry.io/inject-java\":\"true\"}}}}}'"
echo ""
echo "    3. Wait for pod restart, then run verify.sh"
echo ""
echo "    NOTE: The OTel Operator must be installed in the cluster for injection to work."
echo "    If it is not installed, install it first:"
echo "    kubectl apply -f https://github.com/open-telemetry/opentelemetry-operator/releases/download/v0.102.0/opentelemetry-operator.yaml"