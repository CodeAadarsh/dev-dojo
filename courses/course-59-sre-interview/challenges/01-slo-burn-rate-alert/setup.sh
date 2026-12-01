#!/usr/bin/env bash
set -euo pipefail

NAMESPACE="dojo-sre-slo"

echo "==> Setting up: SLO Burn Rate Alerting"

kubectl create namespace "$NAMESPACE" --dry-run=client -o yaml | kubectl apply -f -

# Prometheus CRDs (minimal PrometheusRule CRD)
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

# Recording rules ConfigMap (simulates what a Prometheus operator would load)
kubectl apply -f - << 'EOF'
apiVersion: v1
kind: ConfigMap
metadata:
  name: prometheus-recording-rules
  namespace: dojo-sre-slo
data:
  recording_rules.yml: |
    groups:
    - name: slo_recording_rules
      interval: 30s
      rules:
      - record: job:request_error_rate:ratio_rate5m
        expr: |
          sum(rate(http_requests_total{job="sample-api",status=~"5.."}[5m]))
          /
          sum(rate(http_requests_total{job="sample-api"}[5m]))
      - record: job:request_error_rate:ratio_rate30m
        expr: |
          sum(rate(http_requests_total{job="sample-api",status=~"5.."}[30m]))
          /
          sum(rate(http_requests_total{job="sample-api"}[30m]))
      - record: job:request_error_rate:ratio_rate1h
        expr: |
          sum(rate(http_requests_total{job="sample-api",status=~"5.."}[1h]))
          /
          sum(rate(http_requests_total{job="sample-api"}[1h]))
      - record: job:request_error_rate:ratio_rate6h
        expr: |
          sum(rate(http_requests_total{job="sample-api",status=~"5.."}[6h]))
          /
          sum(rate(http_requests_total{job="sample-api"}[6h]))
EOF

# Sample API deployment (nginx with error injection via config)
kubectl apply -f - << 'EOF'
apiVersion: v1
kind: ConfigMap
metadata:
  name: nginx-error-config
  namespace: dojo-sre-slo
data:
  nginx.conf: |
    events {}
    http {
      server {
        listen 8080;
        location /success {
          return 200 "ok";
        }
        location /error {
          return 500 "server error";
        }
        location /metrics {
          return 200 "# HELP http_requests_total Total HTTP requests\n# TYPE http_requests_total counter\nhttp_requests_total{job=\"sample-api\",status=\"200\"} 9000\nhttp_requests_total{job=\"sample-api\",status=\"500\"} 1000\n";
        }
      }
    }
EOF

kubectl apply -f - << 'EOF'
apiVersion: apps/v1
kind: Deployment
metadata:
  name: sample-api
  namespace: dojo-sre-slo
  labels:
    app: sample-api
spec:
  replicas: 1
  selector:
    matchLabels:
      app: sample-api
  template:
    metadata:
      labels:
        app: sample-api
    spec:
      containers:
      - name: nginx
        image: nginx:1.27-alpine
        ports:
        - containerPort: 8080
        volumeMounts:
        - name: nginx-conf
          mountPath: /etc/nginx/nginx.conf
          subPath: nginx.conf
      volumes:
      - name: nginx-conf
        configMap:
          name: nginx-error-config
EOF

kubectl apply -f - << 'EOF'
apiVersion: v1
kind: Service
metadata:
  name: sample-api
  namespace: dojo-sre-slo
spec:
  selector:
    app: sample-api
  ports:
  - port: 8080
    targetPort: 8080
EOF

# Challenge reward ConfigMap (flag stored encoded)
FLAG_B64=$(printf '%s' 'KUBE{slo_burn_rate_fast_window_1h_threshold_14_4}' | base64)
kubectl apply -f - << EOF
apiVersion: v1
kind: ConfigMap
metadata:
  name: slo-challenge-reward
  namespace: dojo-sre-slo
data:
  flag_b64: "${FLAG_B64}"
EOF

echo ""
echo "==> Setup complete."
echo ""
echo "    Namespace: $NAMESPACE"
echo "    Recording rules ConfigMap: prometheus-recording-rules"
echo "    Sample API: kubectl get deploy sample-api -n $NAMESPACE"
echo ""
echo "    Your task: create a PrometheusRule named 'sre-slo-burn-rate' in namespace $NAMESPACE"
echo "    with HighErrorBudgetBurn (1h window, burn rate 14.4) and"
echo "    MediumErrorBudgetBurn (6h window, burn rate 6) alerts."
echo ""
echo "    See brief.md for exact expressions. Run verify.sh when ready."
