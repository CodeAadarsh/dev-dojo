#!/usr/bin/env bash
set -euo pipefail

NAMESPACE="dojo-otel"

echo "==> Setting up: Metric Cardinality Bomb"

kubectl create namespace "$NAMESPACE" --dry-run=client -o yaml | kubectl apply -f -

# OTel Collector config with intentional high-cardinality label: user_id on a request counter
# The flag is hidden in the annotation of this ConfigMap
kubectl apply -f - << 'EOF'
apiVersion: v1
kind: ConfigMap
metadata:
  name: otel-collector-cardinality-config
  namespace: dojo-otel
  labels:
    challenge: metric-cardinality-bomb
  annotations:
    dojo.challenge/description: "This Collector config adds user_id as a label on http_server_request_total. With millions of users, this creates millions of time series — crushing Prometheus memory and storage. Find the offending label in this config, then look in the annotations of a related ConfigMap for the flag."
    dojo.challenge/cardinality-violation: "metric=http_server_request_total label=user_id — user_id is high-cardinality (1 unique value per user). At 1M users this creates 1M time series instead of a handful."
    dojo.challenge/fix: "Remove user_id from the metric attributes. Use user_id only as a trace/span attribute, not a metric label. For per-user analytics, use traces or logs."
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
      # CARDINALITY BOMB: This transform processor adds user_id as a metric attribute.
      # With 1 million unique users, this creates 1 million Prometheus time series
      # for the http_server_request_total metric alone.
      # This is a classic cardinality explosion pattern — kills Prometheus at scale.
      transform/add-user-id:
        metric_statements:
          - context: datapoint
            statements:
              - set(attributes["user_id"], resource.attributes["enduser.id"])
              - set(attributes["user_email"], resource.attributes["enduser.email"])
      batch:
        timeout: 1s

    exporters:
      prometheus:
        endpoint: "0.0.0.0:8889"
        namespace: dojo

    service:
      pipelines:
        metrics:
          receivers: [otlp]
          processors: [transform/add-user-id, batch]
          exporters: [prometheus]
EOF

# A second ConfigMap that holds the flag in an annotation — the learner discovers it
# after identifying the cardinality violation in the collector config
kubectl apply -f - << 'EOF'
apiVersion: v1
kind: ConfigMap
metadata:
  name: cardinality-incident-report
  namespace: dojo-otel
  labels:
    challenge: metric-cardinality-bomb
  annotations:
    dojo.incident/severity: "P0"
    dojo.incident/title: "Prometheus OOM: metric cardinality explosion"
    dojo.incident/root-cause: "user_id and user_email added as metric labels via OTel Collector transform processor"
    dojo.incident/impact: "Prometheus restarting every 15m, 2TB of TSDB data in 48h, alerting degraded"
    dojo.incident/fix: "Remove user_id and user_email from metric attributes. Use attributes processor with action: delete."
    dojo.incident/flag: "KUBE{high_cardinality_user_id_label_crushes_prometheus}"
data:
  incident_id: "INC-2024-11-29-0042"
  discovered_at: "2026-11-29T03:14:00Z"
  metric: "dojo_http_server_request_total"
  cardinality_before: "12"
  cardinality_after_deploy: "1247893"
  prometheus_memory_before: "2.1GB"
  prometheus_memory_after: "47.8GB"
  resolution: |
    Remove high-cardinality labels from the OTel Collector transform processor.
    Replace transform/add-user-id with:
      attributes/drop-high-cardinality:
        actions:
        - key: user_id
          action: delete
        - key: user_email
          action: delete
EOF

# Deploy a minimal OTel Collector with the broken config
kubectl apply -f - << 'EOF'
apiVersion: apps/v1
kind: Deployment
metadata:
  name: otel-collector-cardinality
  namespace: dojo-otel
  labels:
    app: otel-collector-cardinality
    challenge: metric-cardinality-bomb
spec:
  replicas: 1
  selector:
    matchLabels:
      app: otel-collector-cardinality
  template:
    metadata:
      labels:
        app: otel-collector-cardinality
    spec:
      containers:
      - name: collector
        image: otel/opentelemetry-collector-contrib:0.102.0
        args: ["--config=/conf/config.yaml"]
        ports:
        - containerPort: 4317
        - containerPort: 4318
        - containerPort: 8889
        volumeMounts:
        - name: config
          mountPath: /conf
      volumes:
      - name: config
        configMap:
          name: otel-collector-cardinality-config
          items:
          - key: config.yaml
            path: config.yaml
EOF

echo ""
echo "==> Setup complete."
echo ""
echo "    ConfigMaps in namespace: $NAMESPACE"
echo "      - otel-collector-cardinality-config  (contains the broken Collector config)"
echo "      - cardinality-incident-report         (incident post-mortem)"
echo ""
echo "    YOUR TASK:"
echo "    1. Inspect both ConfigMaps for the cardinality violation"
echo "    2. Find the flag hidden in the annotations of one of these ConfigMaps"
echo ""
echo "    kubectl get configmap -n dojo-otel -l challenge=metric-cardinality-bomb"
echo "    kubectl get configmap <name> -n dojo-otel -o jsonpath='{.metadata.annotations}'"