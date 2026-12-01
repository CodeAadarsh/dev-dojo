#!/usr/bin/env bash
set -euo pipefail

NAMESPACE="dojo-cilium"

echo "==> Setting up: L7 HTTP Policy Enforcement"

kubectl create namespace "$NAMESPACE" --dry-run=client -o yaml | kubectl apply -f -

# Backend: nginx serving /api with GET and POST response differentiation
kubectl apply -f - << 'EOF'
apiVersion: v1
kind: ConfigMap
metadata:
  name: dojo-backend-nginx-conf
  namespace: dojo-cilium
data:
  nginx.conf: |
    events {}
    http {
      server {
        listen 8080;

        location /api {
          if ($request_method = GET) {
            add_header Content-Type application/json;
            return 200 '{"status":"ok","method":"GET","path":"/api"}';
          }
          if ($request_method = POST) {
            add_header Content-Type application/json;
            return 200 '{"status":"ok","method":"POST","path":"/api"}';
          }
          return 405 '{"error":"method not allowed"}';
        }

        location / {
          return 404 '{"error":"not found"}';
        }
      }
    }
EOF

kubectl apply -f - << 'EOF'
apiVersion: apps/v1
kind: Deployment
metadata:
  name: dojo-backend
  namespace: dojo-cilium
  labels:
    app: dojo-backend
spec:
  replicas: 1
  selector:
    matchLabels:
      app: dojo-backend
  template:
    metadata:
      labels:
        app: dojo-backend
        tier: backend
    spec:
      containers:
      - name: nginx
        image: nginx:1.27.3-alpine
        ports:
        - containerPort: 8080
        volumeMounts:
        - name: nginx-conf
          mountPath: /etc/nginx/nginx.conf
          subPath: nginx.conf
      volumes:
      - name: nginx-conf
        configMap:
          name: dojo-backend-nginx-conf
EOF

kubectl apply -f - << 'EOF'
apiVersion: v1
kind: Service
metadata:
  name: dojo-backend
  namespace: dojo-cilium
spec:
  selector:
    app: dojo-backend
  ports:
  - port: 8080
    targetPort: 8080
    protocol: TCP
EOF

kubectl apply -f - << 'EOF'
apiVersion: v1
kind: Pod
metadata:
  name: dojo-client
  namespace: dojo-cilium
  labels:
    app: dojo-client
    tier: client
spec:
  containers:
  - name: curl
    image: curlimages/curl:8.11.1
    command: ["sleep", "3600"]
  restartPolicy: Always
EOF

echo ""
echo "==> Waiting for backend to be ready..."
kubectl rollout status deployment/dojo-backend -n "$NAMESPACE" --timeout=120s
kubectl wait --for=condition=Ready pod/dojo-client -n "$NAMESPACE" --timeout=120s

echo ""
echo "==> Setup complete."
echo ""
echo "    Both GET and POST work currently (no policy):"
echo "    kubectl exec -n dojo-cilium dojo-client -- curl -s http://dojo-backend:8080/api"
echo "    kubectl exec -n dojo-cilium dojo-client -- curl -s -X POST http://dojo-backend:8080/api"
echo ""
echo "    Your task: write CiliumNetworkPolicy 'l7-allow-get' that allows GET /api"
echo "    but denies all POST requests. Apply it and run verify.sh."
