#!/usr/bin/env bash
# setup.sh for 07-gateway-api-httproute
# Installs Envoy Gateway CRDs + controller. Deploys two backends. No Gateway/HTTPRoute — learner creates them.
# Idempotent — safe to re-run.
set -euo pipefail

NS="dojo-envoy"
EG_VERSION="v1.0.0"

kubectl create namespace "$NS" --dry-run=client -o yaml | kubectl apply -f -

# ── Install Envoy Gateway CRDs + controller ──────────────────────────────────
echo "Installing Envoy Gateway $EG_VERSION..."
kubectl apply -f "https://github.com/envoyproxy/gateway/releases/download/${EG_VERSION}/install.yaml" || \
  echo "Warning: Envoy Gateway install may partially fail on kind — CRDs are what matters"

# Wait for CRDs to be established
kubectl wait --for=condition=established crd/gatewayclasses.gateway.networking.k8s.io --timeout=60s 2>/dev/null || true
kubectl wait --for=condition=established crd/gateways.gateway.networking.k8s.io        --timeout=60s 2>/dev/null || true
kubectl wait --for=condition=established crd/httproutes.gateway.networking.k8s.io      --timeout=60s 2>/dev/null || true

# ── Backend api-service ──────────────────────────────────────────────────────
kubectl apply -n "$NS" -f - <<'EOF'
apiVersion: apps/v1
kind: Deployment
metadata:
  name: api-service
spec:
  replicas: 1
  selector:
    matchLabels:
      app: api-service
  template:
    metadata:
      labels:
        app: api-service
    spec:
      containers:
        - name: echo
          image: hashicorp/http-echo:0.2.3
          args: ["-text=api-backend", "-listen=:8080"]
          ports:
            - containerPort: 8080
---
apiVersion: v1
kind: Service
metadata:
  name: api-service
spec:
  selector:
    app: api-service
  ports:
    - port: 8080
      targetPort: 8080
EOF

# ── Backend web-service ──────────────────────────────────────────────────────
kubectl apply -n "$NS" -f - <<'EOF'
apiVersion: apps/v1
kind: Deployment
metadata:
  name: web-service
spec:
  replicas: 1
  selector:
    matchLabels:
      app: web-service
  template:
    metadata:
      labels:
        app: web-service
    spec:
      containers:
        - name: echo
          image: hashicorp/http-echo:0.2.3
          args: ["-text=web-frontend", "-listen=:8080"]
          ports:
            - containerPort: 8080
---
apiVersion: v1
kind: Service
metadata:
  name: web-service
spec:
  selector:
    app: web-service
  ports:
    - port: 8080
      targetPort: 8080
EOF

echo ""
kubectl rollout status -n "$NS" deployment/api-service --timeout=120s
kubectl rollout status -n "$NS" deployment/web-service --timeout=120s
echo ""
echo "Setup complete. Envoy Gateway CRDs installed."
echo ""
echo "Task: Create a GatewayClass, Gateway, and HTTPRoute in namespace $NS."
echo ""
echo "GatewayClass:"
echo "  controllerName: gateway.envoyproxy.io/gatewayclass-controller"
echo ""
echo "Gateway:"
echo "  listener name: http, port: 80, protocol: HTTP"
echo "  allowedRoutes.namespaces.from: Same"
echo ""
echo "HTTPRoute:"
echo "  parentRef: your Gateway"
echo "  rule 1: path prefix /api  → backend api-service:8080"
echo "  rule 2: path prefix /web  → backend web-service:8080"
echo ""
echo "Verify: bash courses/course-54-envoy-xds/challenges/07-gateway-api-httproute/verify.sh"
