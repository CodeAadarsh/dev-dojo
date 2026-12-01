#!/usr/bin/env bash
set -euo pipefail

NAMESPACE="dojo-otel"

echo "==> Setting up: Collector Pipeline Fanout"

kubectl create namespace "$NAMESPACE" --dry-run=client -o yaml | kubectl apply -f -

# OTel Collector config — single exporter (no fanout, no error routing)
# Learner must add: filter processor + second exporter + two pipeline definitions
kubectl apply -f - << 'EOF'
apiVersion: v1
kind: ConfigMap
metadata:
  name: otel-collector-fanout-config
  namespace: dojo-otel
  labels:
    challenge: collector-pipeline-fanout
  annotations:
    dojo.challenge/task: "Add a filter processor, an 'errors-only' exporter, and configure two trace pipelines: one for all traces, one for error-only traces routed to the errors exporter"
data:
  config.yaml: |
    receivers:
      otlp:
        protocols:
          grpc:
            endpoint: 0.0.0.0:4317
          http:
            endpoint: 0.0.0.0:4318

    processors:
      batch:
        timeout: 1s
      # TODO: add a filter processor here that keeps only spans with status ERROR
      # filter/errors:
      #   error_mode: ignore
      #   traces:
      #     span:
      #       - 'status.code != STATUS_CODE_ERROR'

    exporters:
      # This exporter receives ALL traces
      debug:
        verbosity: basic
      # TODO: add a second exporter for errors only
      # debug/errors:
      #   verbosity: detailed

    service:
      pipelines:
        # This pipeline handles all traces
        traces:
          receivers: [otlp]
          processors: [batch]
          exporters: [debug]
        # TODO: add a second pipeline traces/errors that:
        #   uses: receivers: [otlp], processors: [filter/errors, batch], exporters: [debug/errors]
EOF

# Deploy the Collector
kubectl apply -f - << 'EOF'
apiVersion: apps/v1
kind: Deployment
metadata:
  name: otel-collector-fanout
  namespace: dojo-otel
  labels:
    app: otel-collector-fanout
    challenge: collector-pipeline-fanout
spec:
  replicas: 1
  selector:
    matchLabels:
      app: otel-collector-fanout
  template:
    metadata:
      labels:
        app: otel-collector-fanout
    spec:
      containers:
      - name: collector
        image: otel/opentelemetry-collector-contrib:0.102.0
        args: ["--config=/conf/config.yaml"]
        ports:
        - containerPort: 4317
          name: grpc
        - containerPort: 4318
          name: http
        volumeMounts:
        - name: config
          mountPath: /conf
      volumes:
      - name: config
        configMap:
          name: otel-collector-fanout-config
          items:
          - key: config.yaml
            path: config.yaml
EOF

kubectl apply -f - << 'EOF'
apiVersion: v1
kind: Service
metadata:
  name: otel-collector-fanout-svc
  namespace: dojo-otel
  labels:
    challenge: collector-pipeline-fanout
spec:
  selector:
    app: otel-collector-fanout
  ports:
  - name: grpc
    port: 4317
    targetPort: 4317
  - name: http
    port: 4318
    targetPort: 4318
EOF

echo ""
echo "==> Setup complete."
echo ""
echo "    The OTel Collector is running in namespace: $NAMESPACE"
echo "    ConfigMap to fix: otel-collector-fanout-config"
echo ""
echo "    Read the TODO comments in the config.yaml:"
echo "    kubectl get configmap otel-collector-fanout-config -n dojo-otel -o jsonpath='{.data.config\\.yaml}'"
echo ""
echo "    Your goal:"
echo "    1. Add a filter/errors processor that keeps only ERROR-status spans"
echo "    2. Add a debug/errors exporter (second debug exporter with verbosity: detailed)"
echo "    3. Add a traces/errors pipeline: receivers:[otlp] processors:[filter/errors,batch] exporters:[debug/errors]"
echo ""
echo "    After editing, restart the collector and run verify.sh"
echo "    kubectl rollout restart deployment/otel-collector-fanout -n dojo-otel"