#!/usr/bin/env bash
set -euo pipefail

NAMESPACE="dojo-otel"

echo "==> Setting up: Tail Sampling Processor"

kubectl create namespace "$NAMESPACE" --dry-run=client -o yaml | kubectl apply -f -

# OTel Collector config WITHOUT tail_sampling — the learner must add it
kubectl apply -f - << 'EOF'
apiVersion: v1
kind: ConfigMap
metadata:
  name: otel-collector-tailsampling-config
  namespace: dojo-otel
  labels:
    challenge: tail-sampling-processor
  annotations:
    dojo.challenge/task: "Add a tail_sampling processor with two policies: errors-policy (keep 100% of ERROR spans) and probabilistic-policy (keep 10% of non-error spans)"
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
      memory_limiter:
        check_interval: 1s
        limit_mib: 300
      batch:
        timeout: 1s
        send_batch_size: 512
      # TODO: Add tail_sampling processor here with:
      #   decision_wait: 10s
      #   policies:
      #     - name: errors-policy
      #       type: status_code
      #       status_code: {status_codes: [ERROR]}
      #     - name: success-probabilistic
      #       type: probabilistic
      #       probabilistic: {sampling_percentage: 10}

    exporters:
      debug:
        verbosity: basic

    service:
      pipelines:
        traces:
          receivers: [otlp]
          processors: [memory_limiter, batch]
          # TODO: Add tail_sampling to processors list (before batch)
          exporters: [debug]
EOF

# Deploy the Collector
kubectl apply -f - << 'EOF'
apiVersion: apps/v1
kind: Deployment
metadata:
  name: otel-collector-tailsampling
  namespace: dojo-otel
  labels:
    app: otel-collector-tailsampling
    challenge: tail-sampling-processor
spec:
  replicas: 1
  selector:
    matchLabels:
      app: otel-collector-tailsampling
  template:
    metadata:
      labels:
        app: otel-collector-tailsampling
    spec:
      containers:
      - name: collector
        image: otel/opentelemetry-collector-contrib:0.102.0
        args: ["--config=/conf/config.yaml"]
        ports:
        - containerPort: 4317
        - containerPort: 4318
        volumeMounts:
        - name: config
          mountPath: /conf
      volumes:
      - name: config
        configMap:
          name: otel-collector-tailsampling-config
          items:
          - key: config.yaml
            path: config.yaml
EOF

echo ""
echo "==> Setup complete."
echo ""
echo "    ConfigMap to edit: otel-collector-tailsampling-config in namespace $NAMESPACE"
echo ""
echo "    kubectl edit configmap otel-collector-tailsampling-config -n dojo-otel"
echo ""
echo "    Add the tail_sampling processor with:"
echo "      - errors-policy: type status_code, keeps ERROR spans (100%)"
echo "      - success-probabilistic: type probabilistic, keeps 10% of remaining traces"
echo ""
echo "    After editing, restart the collector:"
echo "    kubectl rollout restart deployment/otel-collector-tailsampling -n dojo-otel"