#!/usr/bin/env bash
set -euo pipefail

NAMESPACE="dojo-cilium"

echo "==> Setting up: Identity-Based Service Isolation"

kubectl create namespace "$NAMESPACE" --dry-run=client -o yaml | kubectl apply -f -

# Deploy three service pods
for TIER in frontend api db; do
  PORT=$((8080 + $(echo "$TIER" | awk '/frontend/{print 0} /api/{print 1} /db/{print 2}')))
  PORT=$((8080 + (TIER == "frontend" ? 0 : TIER == "api" ? 1 : 2)))

  kubectl apply -f - << EOF
apiVersion: v1
kind: Pod
metadata:
  name: iso-${TIER}
  namespace: ${NAMESPACE}
  labels:
    app: iso-${TIER}
    tier: ${TIER}
spec:
  containers:
  - name: nc
    image: busybox:1.37.0
    command: ["sh", "-c", "while true; do nc -lk -p 808$((TIER == "frontend" ? 0 : TIER == "api" ? 1 : 2)) -e echo ${TIER}-pong; done"]
  restartPolicy: Always
EOF
done

# Simpler approach without bash arithmetic in heredoc
kubectl apply -f - << 'EOF'
apiVersion: v1
kind: Pod
metadata:
  name: iso-frontend
  namespace: dojo-cilium
  labels:
    app: iso-frontend
    tier: frontend
spec:
  containers:
  - name: nc
    image: busybox:1.37.0
    command: ["sh", "-c", "while true; do nc -lk -p 8080 -e echo frontend-pong; done"]
  restartPolicy: Always
EOF

kubectl apply -f - << 'EOF'
apiVersion: v1
kind: Pod
metadata:
  name: iso-api
  namespace: dojo-cilium
  labels:
    app: iso-api
    tier: api
spec:
  containers:
  - name: nc
    image: busybox:1.37.0
    command: ["sh", "-c", "while true; do nc -lk -p 8081 -e echo api-pong; done"]
  restartPolicy: Always
EOF

kubectl apply -f - << 'EOF'
apiVersion: v1
kind: Pod
metadata:
  name: iso-db
  namespace: dojo-cilium
  labels:
    app: iso-db
    tier: db
spec:
  containers:
  - name: nc
    image: busybox:1.37.0
    command: ["sh", "-c", "while true; do nc -lk -p 8082 -e echo db-pong; done"]
  restartPolicy: Always
EOF

# Services
for TIER_PORT in "frontend:8080" "api:8081" "db:8082"; do
  TIER="${TIER_PORT%%:*}"
  PORT="${TIER_PORT##*:}"
  kubectl apply -f - << EOF
apiVersion: v1
kind: Service
metadata:
  name: iso-${TIER}
  namespace: ${NAMESPACE}
spec:
  selector:
    app: iso-${TIER}
  ports:
  - port: ${PORT}
    targetPort: ${PORT}
    protocol: TCP
EOF
done

echo ""
echo "==> Waiting for pods..."
kubectl wait --for=condition=Ready pod/iso-frontend pod/iso-api pod/iso-db \
  -n "$NAMESPACE" --timeout=120s

echo ""
echo "==> Setup complete. Three pods running, no policies applied."
echo ""
echo "    Topology:  iso-frontend --> iso-api:8081 --> iso-db:8082"
echo ""
echo "    Your task: write 3 CiliumNetworkPolicies:"
echo "    - iso-frontend-policy (endpointSelector: app=iso-frontend)"
echo "    - iso-api-policy      (endpointSelector: app=iso-api, allow ingress from frontend on 8081)"
echo "    - iso-db-policy       (endpointSelector: app=iso-db, allow ingress from api on 8082)"
