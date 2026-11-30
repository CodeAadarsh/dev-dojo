#!/usr/bin/env bash
set -euo pipefail

NAMESPACE="dojo-backstage"

echo "==> Setting up: Permission Policy — Restrict Catalog Delete"

# Idempotent namespace
kubectl create namespace "$NAMESPACE" --dry-run=client -o yaml | kubectl apply -f -

# Backstage deployment (backstage/backstage:1.27.0, minimal config)
kubectl apply -f - << 'EOF'
apiVersion: v1
kind: ConfigMap
metadata:
  name: backstage-app-config
  namespace: dojo-backstage
data:
  app-config.yaml: |
    app:
      title: Dojo Backstage
      baseUrl: http://localhost:3000
    backend:
      baseUrl: http://localhost:7007
      listen:
        port: 7007
      database:
        client: better-sqlite3
        connection: ':memory:'
    auth:
      providers: {}
    catalog:
      rules:
        - allow: [Component, API, System, Group, User, Location, Template, Resource]
      locations: []
    permission:
      enabled: true
EOF

kubectl apply -f - << 'EOF'
apiVersion: apps/v1
kind: Deployment
metadata:
  name: backstage
  namespace: dojo-backstage
  labels:
    app: backstage
spec:
  replicas: 1
  selector:
    matchLabels:
      app: backstage
  template:
    metadata:
      labels:
        app: backstage
    spec:
      containers:
      - name: backstage
        image: backstage/backstage:1.27.0
        ports:
        - containerPort: 7007
          name: http
        env:
        - name: NODE_ENV
          value: "production"
        volumeMounts:
        - name: app-config
          mountPath: /app/app-config.yaml
          subPath: app-config.yaml
      volumes:
      - name: app-config
        configMap:
          name: backstage-app-config
EOF

kubectl apply -f - << 'EOF'
apiVersion: v1
kind: Service
metadata:
  name: backstage
  namespace: dojo-backstage
spec:
  selector:
    app: backstage
  ports:
  - port: 7007
    targetPort: 7007
    name: http
  type: ClusterIP
EOF

echo ""
echo "==> Backstage deployed in namespace '$NAMESPACE'."
echo ""
echo "    Wait for pod to be Running:"
echo "    kubectl get pods -n $NAMESPACE"
echo ""
echo "    Your tasks:"
echo "    1. Create ConfigMap 'dojo-permission-policy' in $NAMESPACE with:"
echo "       key: policy-registration.txt"
echo "       value: ownership-policy-registered"
echo "       label: dojo.backstage.io/policy=ownership"
echo ""
echo "    2. Patch the backstage deployment to add env var:"
echo "       BACKSTAGE_PERMISSION_POLICY=ownership"
echo ""
echo "    Then run: bash verify.sh"
