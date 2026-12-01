#!/usr/bin/env bash
set -euo pipefail

NAMESPACE="dojo-sre-cb"

echo "==> Setting up: Circuit Breaker Implementation"

kubectl create namespace "$NAMESPACE" --dry-run=client -o yaml | kubectl apply -f -

# Install minimal Istio DestinationRule CRD
kubectl apply -f - << 'EOF'
apiVersion: apiextensions.k8s.io/v1
kind: CustomResourceDefinition
metadata:
  name: destinationrules.networking.istio.io
spec:
  group: networking.istio.io
  names:
    kind: DestinationRule
    listKind: DestinationRuleList
    plural: destinationrules
    singular: destinationrule
    shortNames:
    - dr
  scope: Namespaced
  versions:
  - name: v1alpha3
    served: true
    storage: true
    schema:
      openAPIV3Schema:
        type: object
        x-kubernetes-preserve-unknown-fields: true
  - name: v1beta1
    served: true
    storage: false
    schema:
      openAPIV3Schema:
        type: object
        x-kubernetes-preserve-unknown-fields: true
  - name: v1
    served: true
    storage: false
    schema:
      openAPIV3Schema:
        type: object
        x-kubernetes-preserve-unknown-fields: true
EOF

# Flaky service: nginx returning 503 on /flaky and 200 on /health
kubectl apply -f - << 'EOF'
apiVersion: v1
kind: ConfigMap
metadata:
  name: flaky-service-config
  namespace: dojo-sre-cb
data:
  nginx.conf: |
    events {}
    http {
      server {
        listen 80;
        location /flaky {
          return 503 "service unavailable";
        }
        location /health {
          return 200 "healthy";
        }
        location / {
          return 503 "service unavailable";
        }
      }
    }
EOF

kubectl apply -f - << 'EOF'
apiVersion: apps/v1
kind: Deployment
metadata:
  name: flaky-service
  namespace: dojo-sre-cb
  labels:
    app: flaky-service
spec:
  replicas: 2
  selector:
    matchLabels:
      app: flaky-service
  template:
    metadata:
      labels:
        app: flaky-service
    spec:
      containers:
      - name: nginx
        image: nginx:1.27-alpine
        ports:
        - containerPort: 80
        volumeMounts:
        - name: nginx-conf
          mountPath: /etc/nginx/nginx.conf
          subPath: nginx.conf
      volumes:
      - name: nginx-conf
        configMap:
          name: flaky-service-config
EOF

kubectl apply -f - << 'EOF'
apiVersion: v1
kind: Service
metadata:
  name: flaky-service
  namespace: dojo-sre-cb
spec:
  selector:
    app: flaky-service
  ports:
  - port: 80
    targetPort: 80
EOF

# Consumer service that calls flaky-service
kubectl apply -f - << 'EOF'
apiVersion: apps/v1
kind: Deployment
metadata:
  name: consumer-service
  namespace: dojo-sre-cb
  labels:
    app: consumer-service
spec:
  replicas: 1
  selector:
    matchLabels:
      app: consumer-service
  template:
    metadata:
      labels:
        app: consumer-service
    spec:
      containers:
      - name: curl
        image: curlimages/curl:8.10.1
        command: ["sleep", "3600"]
EOF

# Challenge reward ConfigMap
FLAG_B64=$(printf '%s' 'KUBE{circuit_breaker_consecutive_errors_5_ejection_percent_100}' | base64)
kubectl apply -f - << EOF
apiVersion: v1
kind: ConfigMap
metadata:
  name: cb-challenge-reward
  namespace: dojo-sre-cb
data:
  flag_b64: "${FLAG_B64}"
EOF

echo ""
echo "==> Setup complete."
echo "    Namespace: $NAMESPACE"
echo "    Flaky service: kubectl get svc flaky-service -n $NAMESPACE"
echo "    Consumer pod: kubectl get pod -n $NAMESPACE -l app=consumer-service"
echo ""
echo "    Your task: create a DestinationRule named 'flaky-service-cb'"
echo "    with consecutiveGatewayErrors: 5 and maxEjectionPercent: 100"
echo ""
echo "    See brief.md for the full YAML template."
echo "    Run verify.sh when done."
