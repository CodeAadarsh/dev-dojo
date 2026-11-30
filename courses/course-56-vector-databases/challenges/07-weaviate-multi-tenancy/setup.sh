#!/usr/bin/env bash
set -euo pipefail

NS="dojo-weaviate"

kubectl get ns "$NS" >/dev/null 2>&1 || kubectl create ns "$NS"

kubectl -n "$NS" apply -f - << 'EOF'
apiVersion: apps/v1
kind: Deployment
metadata:
  name: weaviate
  namespace: dojo-weaviate
spec:
  replicas: 1
  selector:
    matchLabels:
      app: weaviate
  template:
    metadata:
      labels:
        app: weaviate
    spec:
      containers:
      - name: weaviate
        image: semitechnologies/weaviate:1.25.0
        ports:
        - containerPort: 8080
          name: http
        - containerPort: 50051
          name: grpc
        env:
        - name: QUERY_DEFAULTS_LIMIT
          value: "25"
        - name: AUTHENTICATION_ANONYMOUS_ACCESS_ENABLED
          value: "true"
        - name: PERSISTENCE_DATA_PATH
          value: /var/lib/weaviate
        - name: DEFAULT_VECTORIZER_MODULE
          value: none
        - name: ENABLE_MODULES
          value: ""
        - name: CLUSTER_HOSTNAME
          value: weaviate-node-0
        resources:
          requests:
            memory: "512Mi"
            cpu: "250m"
          limits:
            memory: "2Gi"
            cpu: "1000m"
        readinessProbe:
          httpGet:
            path: /v1/.well-known/ready
            port: 8080
          initialDelaySeconds: 20
          periodSeconds: 5
        livenessProbe:
          httpGet:
            path: /v1/.well-known/live
            port: 8080
          initialDelaySeconds: 30
          periodSeconds: 10
---
apiVersion: v1
kind: Service
metadata:
  name: weaviate
  namespace: dojo-weaviate
spec:
  selector:
    app: weaviate
  ports:
  - name: http
    port: 80
    targetPort: 8080
  - name: grpc
    port: 50051
    targetPort: 50051
EOF

echo "Waiting for Weaviate to be ready..."
kubectl -n "$NS" wait deployment/weaviate --for=condition=Available --timeout=180s

echo ""
echo "Weaviate 1.25.0 is running in namespace: $NS"
echo ""
echo "Port-forward to interact:"
echo "  kubectl -n $NS port-forward svc/weaviate 8080:80 &"
echo ""
echo "Or use kubectl exec inside the pod:"
echo "  kubectl -n $NS exec deploy/weaviate -- curl http://localhost:8080/v1/schema"
echo ""
echo "Your task:"
echo "  1. Create class 'Article' with multiTenancyConfig.enabled=true"
echo "  2. Add tenants: tenant-alpha, tenant-beta, tenant-gamma"
