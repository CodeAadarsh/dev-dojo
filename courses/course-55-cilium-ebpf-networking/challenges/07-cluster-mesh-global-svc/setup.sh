#!/usr/bin/env bash
set -euo pipefail

echo "==> Setting up: Cluster Mesh Global Service"

for NS in dojo-mesh-local dojo-mesh-remote; do
  kubectl create namespace "$NS" --dry-run=client -o yaml | kubectl apply -f -
done

# Deploy backend in "local cluster" namespace
kubectl apply -f - << 'EOF'
apiVersion: apps/v1
kind: Deployment
metadata:
  name: mesh-backend
  namespace: dojo-mesh-local
  labels:
    app: mesh-backend
spec:
  replicas: 2
  selector:
    matchLabels:
      app: mesh-backend
  template:
    metadata:
      labels:
        app: mesh-backend
        cluster: local
    spec:
      containers:
      - name: nginx
        image: nginx:1.27.3-alpine
        ports:
        - containerPort: 8080
        volumeMounts:
        - name: conf
          mountPath: /etc/nginx/conf.d/default.conf
          subPath: default.conf
      volumes:
      - name: conf
        configMap:
          name: mesh-backend-nginx-local
EOF

kubectl apply -f - << 'EOF'
apiVersion: v1
kind: ConfigMap
metadata:
  name: mesh-backend-nginx-local
  namespace: dojo-mesh-local
data:
  default.conf: |
    server {
      listen 8080;
      location / {
        add_header Content-Type application/json;
        return 200 '{"cluster":"local","ready":true}';
      }
    }
EOF

kubectl apply -f - << 'EOF'
apiVersion: v1
kind: Service
metadata:
  name: mesh-backend
  namespace: dojo-mesh-local
spec:
  selector:
    app: mesh-backend
  ports:
  - port: 8080
    targetPort: 8080
    protocol: TCP
EOF

# Deploy backend in "remote cluster" namespace
kubectl apply -f - << 'EOF'
apiVersion: apps/v1
kind: Deployment
metadata:
  name: mesh-backend
  namespace: dojo-mesh-remote
  labels:
    app: mesh-backend
spec:
  replicas: 2
  selector:
    matchLabels:
      app: mesh-backend
  template:
    metadata:
      labels:
        app: mesh-backend
        cluster: remote
    spec:
      containers:
      - name: nginx
        image: nginx:1.27.3-alpine
        ports:
        - containerPort: 8080
        volumeMounts:
        - name: conf
          mountPath: /etc/nginx/conf.d/default.conf
          subPath: default.conf
      volumes:
      - name: conf
        configMap:
          name: mesh-backend-nginx-remote
EOF

kubectl apply -f - << 'EOF'
apiVersion: v1
kind: ConfigMap
metadata:
  name: mesh-backend-nginx-remote
  namespace: dojo-mesh-remote
data:
  default.conf: |
    server {
      listen 8080;
      location / {
        add_header Content-Type application/json;
        return 200 '{"cluster":"remote","ready":true}';
      }
    }
EOF

kubectl apply -f - << 'EOF'
apiVersion: v1
kind: Service
metadata:
  name: mesh-backend
  namespace: dojo-mesh-remote
spec:
  selector:
    app: mesh-backend
  ports:
  - port: 8080
    targetPort: 8080
    protocol: TCP
EOF

echo ""
echo "==> Waiting for deployments..."
kubectl rollout status deployment/mesh-backend -n dojo-mesh-local --timeout=120s
kubectl rollout status deployment/mesh-backend -n dojo-mesh-remote --timeout=120s

echo ""
echo "==> Setup complete. Two 'cluster' namespaces ready."
echo ""
echo "    Your task: annotate BOTH Services with:"
echo "      service.cilium.io/global=true"
echo "      service.cilium.io/shared=true"
echo ""
echo "    kubectl annotate service mesh-backend -n dojo-mesh-local \\"
echo "      service.cilium.io/global=true service.cilium.io/shared=true"
echo ""
echo "    kubectl annotate service mesh-backend -n dojo-mesh-remote \\"
echo "      service.cilium.io/global=true service.cilium.io/shared=true"
echo ""
echo "    Then run: bash verify.sh"
