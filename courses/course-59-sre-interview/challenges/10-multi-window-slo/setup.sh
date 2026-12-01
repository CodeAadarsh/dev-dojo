#!/usr/bin/env bash
set -euo pipefail

NAMESPACE="dojo-sre-mwslo"

echo "==> Setting up: Full Multi-Window SLO System"

kubectl create namespace "$NAMESPACE" --dry-run=client -o yaml | kubectl apply -f -

# PrometheusRule CRD (idempotent — may already exist from challenge 01)
kubectl apply -f - << 'EOF'
apiVersion: apiextensions.k8s.io/v1
kind: CustomResourceDefinition
metadata:
  name: prometheusrules.monitoring.coreos.com
spec:
  group: monitoring.coreos.com
  names:
    kind: PrometheusRule
    listKind: PrometheusRuleList
    plural: prometheusrules
    singular: prometheusrule
  scope: Namespaced
  versions:
  - name: v1
    served: true
    storage: true
    schema:
      openAPIV3Schema:
        type: object
        x-kubernetes-preserve-unknown-fields: true
EOF

# Recording rules ConfigMap for checkout-api (all windows)
kubectl apply -f - << 'EOF'
apiVersion: v1
kind: ConfigMap
metadata:
  name: checkout-api-recording-rules
  namespace: dojo-sre-mwslo
data:
  recording_rules.yml: |
    groups:
    - name: checkout_api_slo_recording
      interval: 30s
      rules:
      - record: job:request_error_rate:ratio_rate5m
        expr: |
          sum(rate(http_requests_total{job="checkout-api",status=~"5.."}[5m]))
          / sum(rate(http_requests_total{job="checkout-api"}[5m]))
      - record: job:request_error_rate:ratio_rate30m
        expr: |
          sum(rate(http_requests_total{job="checkout-api",status=~"5.."}[30m]))
          / sum(rate(http_requests_total{job="checkout-api"}[30m]))
      - record: job:request_error_rate:ratio_rate1h
        expr: |
          sum(rate(http_requests_total{job="checkout-api",status=~"5.."}[1h]))
          / sum(rate(http_requests_total{job="checkout-api"}[1h]))
      - record: job:request_error_rate:ratio_rate6h
        expr: |
          sum(rate(http_requests_total{job="checkout-api",status=~"5.."}[6h]))
          / sum(rate(http_requests_total{job="checkout-api"}[6h]))
      - record: job:request_error_rate:ratio_rate3d
        expr: |
          sum(rate(http_requests_total{job="checkout-api",status=~"5.."}[3d]))
          / sum(rate(http_requests_total{job="checkout-api"}[3d]))
      - record: job:request_error_rate:ratio_rate30d
        expr: |
          sum(rate(http_requests_total{job="checkout-api",status=~"5.."}[30d]))
          / sum(rate(http_requests_total{job="checkout-api"}[30d]))
EOF

# checkout-api deployment
kubectl apply -f - << 'EOF'
apiVersion: apps/v1
kind: Deployment
metadata:
  name: checkout-api
  namespace: dojo-sre-mwslo
  labels:
    app: checkout-api
spec:
  replicas: 2
  selector:
    matchLabels:
      app: checkout-api
  template:
    metadata:
      labels:
        app: checkout-api
    spec:
      containers:
      - name: nginx
        image: nginx:1.27-alpine
        ports:
        - containerPort: 80
EOF

kubectl apply -f - << 'EOF'
apiVersion: v1
kind: Service
metadata:
  name: checkout-api
  namespace: dojo-sre-mwslo
spec:
  selector:
    app: checkout-api
  ports:
  - port: 80
    targetPort: 80
EOF

# Challenge reward ConfigMap
FLAG_B64=$(printf '%s' 'KUBE{multi_window_slo_1h_6h_3d_30d_burn_rate_alerts_active}' | base64)
kubectl apply -f - << EOF
apiVersion: v1
kind: ConfigMap
metadata:
  name: mwslo-challenge-reward
  namespace: dojo-sre-mwslo
data:
  flag_b64: "${FLAG_B64}"
EOF

echo ""
echo "==> Setup complete."
echo "    Namespace: $NAMESPACE"
echo "    Recording rules ConfigMap: checkout-api-recording-rules"
echo "    Service: checkout-api"
echo ""
echo "    Your task:"
echo "    1. Create PrometheusRule 'checkout-api-slo-alerts' with 4 burn rate alerts"
echo "       (1h/6h/3d/30d windows, thresholds: 0.0144, 0.006, 0.003, 0.001)"
echo "    2. Create ConfigMap 'checkout-api-slo-dashboard' with key 'dashboard.json'"
echo "       containing JSON with title: 'Checkout API SLO'"
echo ""
echo "    See brief.md for exact requirements. Run verify.sh when done."
