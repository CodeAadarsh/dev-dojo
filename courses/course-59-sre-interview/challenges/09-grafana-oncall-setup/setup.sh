#!/usr/bin/env bash
set -euo pipefail

NAMESPACE="dojo-sre-oncall"

echo "==> Setting up: Grafana OnCall Setup"

kubectl create namespace "$NAMESPACE" --dry-run=client -o yaml | kubectl apply -f -

# MySQL for OnCall backend
kubectl apply -f - << 'EOF'
apiVersion: v1
kind: Secret
metadata:
  name: mysql-secret
  namespace: dojo-sre-oncall
type: Opaque
stringData:
  MYSQL_ROOT_PASSWORD: "dojoroot1337"
  MYSQL_DATABASE: "oncall"
  MYSQL_USER: "oncall"
  MYSQL_PASSWORD: "oncallpass"
EOF

kubectl apply -f - << 'EOF'
apiVersion: apps/v1
kind: Deployment
metadata:
  name: mysql
  namespace: dojo-sre-oncall
  labels:
    app: mysql
spec:
  replicas: 1
  selector:
    matchLabels:
      app: mysql
  template:
    metadata:
      labels:
        app: mysql
    spec:
      containers:
      - name: mysql
        image: mysql:8.0.36
        env:
        - name: MYSQL_ROOT_PASSWORD
          valueFrom:
            secretKeyRef:
              name: mysql-secret
              key: MYSQL_ROOT_PASSWORD
        - name: MYSQL_DATABASE
          valueFrom:
            secretKeyRef:
              name: mysql-secret
              key: MYSQL_DATABASE
        - name: MYSQL_USER
          valueFrom:
            secretKeyRef:
              name: mysql-secret
              key: MYSQL_USER
        - name: MYSQL_PASSWORD
          valueFrom:
            secretKeyRef:
              name: mysql-secret
              key: MYSQL_PASSWORD
        ports:
        - containerPort: 3306
        resources:
          limits:
            memory: "512Mi"
            cpu: "500m"
EOF

kubectl apply -f - << 'EOF'
apiVersion: v1
kind: Service
metadata:
  name: mysql
  namespace: dojo-sre-oncall
spec:
  selector:
    app: mysql
  ports:
  - port: 3306
    targetPort: 3306
EOF

# Grafana OnCall deployment
kubectl apply -f - << 'EOF'
apiVersion: apps/v1
kind: Deployment
metadata:
  name: grafana-oncall
  namespace: dojo-sre-oncall
  labels:
    app: grafana-oncall
spec:
  replicas: 1
  selector:
    matchLabels:
      app: grafana-oncall
  template:
    metadata:
      labels:
        app: grafana-oncall
    spec:
      initContainers:
      - name: wait-for-mysql
        image: busybox:1.36.1
        command: ['sh', '-c', 'until nc -z mysql 3306; do echo waiting for mysql; sleep 2; done']
      containers:
      - name: oncall
        image: grafana/oncall:v1.5.0
        env:
        - name: DATABASE_TYPE
          value: "mysql"
        - name: DATABASE_HOST
          value: "mysql"
        - name: DATABASE_PORT
          value: "3306"
        - name: DATABASE_NAME
          value: "oncall"
        - name: DATABASE_USER
          value: "oncall"
        - name: DATABASE_PASSWORD
          valueFrom:
            secretKeyRef:
              name: mysql-secret
              key: MYSQL_PASSWORD
        - name: SECRET_KEY
          value: "dojo-secret-key-not-for-production"
        - name: BASE_URL
          value: "http://grafana-oncall:8080"
        ports:
        - containerPort: 8080
        resources:
          limits:
            memory: "512Mi"
            cpu: "500m"
EOF

kubectl apply -f - << 'EOF'
apiVersion: v1
kind: Service
metadata:
  name: grafana-oncall
  namespace: dojo-sre-oncall
spec:
  selector:
    app: grafana-oncall
  ports:
  - port: 8080
    targetPort: 8080
EOF

# Challenge reward ConfigMap
FLAG_B64=$(printf '%s' 'KUBE{grafana_oncall_schedule_rotation_webhook_configured}' | base64)
kubectl apply -f - << EOF
apiVersion: v1
kind: ConfigMap
metadata:
  name: oncall-challenge-reward
  namespace: dojo-sre-oncall
data:
  flag_b64: "${FLAG_B64}"
EOF

echo ""
echo "==> Setup complete. Grafana OnCall deploying (may take 2-3 minutes)."
echo "    Namespace: $NAMESPACE"
echo ""
echo "    Check pod status: kubectl get pods -n $NAMESPACE"
echo ""
echo "    Your task: create three ConfigMaps:"
echo "      1. oncall-schedule (schedule_name, rotation_type, members)"
echo "      2. oncall-escalation-chain (chain_name, step_1..step_3)"
echo "      3. oncall-webhook-integration (integration_name, integration_type, url_path)"
echo ""
echo "    See brief.md for exact field names. Run verify.sh when done."
