#!/usr/bin/env bash
set -euo pipefail

NAMESPACE="dojo-otel"

echo "==> Setting up: Exemplar Linking"

kubectl create namespace "$NAMESPACE" --dry-run=client -o yaml | kubectl apply -f -

# OTel Collector config — intentionally broken exemplar setup:
# The prometheus exporter is missing 'send_exemplars: true'
# and the pipeline is missing the exemplar processor
kubectl apply -f - << 'EOF'
apiVersion: v1
kind: ConfigMap
metadata:
  name: otel-collector-exemplar-config
  namespace: dojo-otel
  labels:
    challenge: exemplar-linking
  annotations:
    dojo.challenge/task: "Fix this config: add 'send_exemplars: true' to the prometheusexporter and add the transform processor to pass exemplars through"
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
        send_batch_size: 512
      # BROKEN: missing transform processor that enables exemplar passthrough
      # To fix: add a transform processor here that sets exemplar filter to AlwaysOn

    exporters:
      prometheus:
        endpoint: "0.0.0.0:8889"
        namespace: dojo
        # BROKEN: send_exemplars is missing (should be: send_exemplars: true)
        resource_to_telemetry_conversion:
          enabled: true

    service:
      pipelines:
        metrics:
          receivers: [otlp]
          processors: [batch]
          # BROKEN: missing transform processor in pipeline
          exporters: [prometheus]
EOF

# Prometheus scrape config — intentionally broken: enable_exemplar_storage is missing
kubectl apply -f - << 'EOF'
apiVersion: v1
kind: ConfigMap
metadata:
  name: prometheus-scrape-config
  namespace: dojo-otel
  labels:
    challenge: exemplar-linking
  annotations:
    dojo.challenge/task: "Fix this config: add 'enable_exemplar_storage: true' under the scrape job for otel-collector"
data:
  prometheus.yml: |
    global:
      scrape_interval: 15s
      evaluation_interval: 15s

    scrape_configs:
      - job_name: otel-collector
        static_configs:
          - targets: ['otel-collector-svc:8889']
        # BROKEN: missing 'enable_exemplar_storage: true'
        # To fix: add the following line:
        #   enable_exemplar_storage: true
        metric_relabel_configs:
          - source_labels: [__name__]
            regex: dojo_.*
            action: keep
EOF

# Deploy a minimal OTel Collector
kubectl apply -f - << 'EOF'
apiVersion: apps/v1
kind: Deployment
metadata:
  name: otel-collector-exemplar
  namespace: dojo-otel
  labels:
    app: otel-collector-exemplar
    challenge: exemplar-linking
spec:
  replicas: 1
  selector:
    matchLabels:
      app: otel-collector-exemplar
  template:
    metadata:
      labels:
        app: otel-collector-exemplar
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
        - containerPort: 8889
          name: prometheus
        volumeMounts:
        - name: config
          mountPath: /conf
      volumes:
      - name: config
        configMap:
          name: otel-collector-exemplar-config
          items:
          - key: config.yaml
            path: config.yaml
EOF

kubectl apply -f - << 'EOF'
apiVersion: v1
kind: Service
metadata:
  name: otel-collector-svc
  namespace: dojo-otel
  labels:
    challenge: exemplar-linking
spec:
  selector:
    app: otel-collector-exemplar
  ports:
  - name: grpc
    port: 4317
    targetPort: 4317
  - name: http
    port: 4318
    targetPort: 4318
  - name: prometheus
    port: 8889
    targetPort: 8889
EOF

echo ""
echo "==> Setup complete."
echo ""
echo "    The OTel Collector is running in namespace: $NAMESPACE"
echo "    ConfigMaps to fix:"
echo "      - otel-collector-exemplar-config (add send_exemplars: true to prometheusexporter)"
echo "      - prometheus-scrape-config (add enable_exemplar_storage: true to scrape job)"
echo ""
echo "    Read the annotation on each ConfigMap for hints:"
echo "    kubectl get configmap otel-collector-exemplar-config -n dojo-otel -o jsonpath='{.metadata.annotations}'"
echo "    kubectl get configmap prometheus-scrape-config -n dojo-otel -o jsonpath='{.metadata.annotations}'"
echo ""
echo "    After fixing both ConfigMaps, run verify.sh"