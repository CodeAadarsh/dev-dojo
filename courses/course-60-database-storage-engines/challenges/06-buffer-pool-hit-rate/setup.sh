#!/usr/bin/env bash
set -euo pipefail

NAMESPACE="dojo-buffer-pool"

echo "==> Setting up: Buffer Pool Hit Rate"

kubectl create namespace "$NAMESPACE" --dry-run=client -o yaml | kubectl apply -f -

kubectl apply -f - << 'EOF'
apiVersion: v1
kind: ConfigMap
metadata:
  name: postgres-buf-config
  namespace: dojo-buffer-pool
data:
  postgresql.conf: |
    shared_buffers = 16MB
    effective_cache_size = 32MB
    max_connections = 20
    listen_addresses = '*'
    log_destination = 'stderr'
    logging_collector = off
EOF

kubectl apply -f - << 'EOF'
apiVersion: apps/v1
kind: Deployment
metadata:
  name: postgres-buf
  namespace: dojo-buffer-pool
  labels:
    app: postgres-buf
spec:
  replicas: 1
  selector:
    matchLabels:
      app: postgres-buf
  template:
    metadata:
      labels:
        app: postgres-buf
    spec:
      containers:
      - name: postgres
        image: postgres:16-alpine
        env:
        - name: POSTGRES_USER
          value: postgres
        - name: POSTGRES_PASSWORD
          value: postgres
        - name: POSTGRES_DB
          value: bufdb
        - name: PGDATA
          value: /var/lib/postgresql/data/pgdata
        args:
        - postgres
        - -c
        - config_file=/etc/postgresql/postgresql.conf
        ports:
        - containerPort: 5432
        volumeMounts:
        - name: pg-config
          mountPath: /etc/postgresql
        readinessProbe:
          exec:
            command: ["pg_isready", "-U", "postgres", "-d", "bufdb"]
          initialDelaySeconds: 5
          periodSeconds: 3
      volumes:
      - name: pg-config
        configMap:
          name: postgres-buf-config
EOF

echo "==> Waiting for postgres pod..."
kubectl wait --for=condition=Ready pod -l app=postgres-buf -n "$NAMESPACE" --timeout=90s

echo "==> Creating readings table with 100,000 rows..."
kubectl exec -n "$NAMESPACE" deploy/postgres-buf -- \
  psql -U postgres -d bufdb -c "
    CREATE TABLE IF NOT EXISTS readings (
      id SERIAL PRIMARY KEY,
      sensor_id INTEGER NOT NULL,
      measured_at TIMESTAMPTZ DEFAULT NOW(),
      value DOUBLE PRECISION NOT NULL
    );
    INSERT INTO readings (sensor_id, value)
      SELECT (g % 500) + 1, random() * 100
      FROM generate_series(1, 100000) AS g;
    CREATE INDEX IF NOT EXISTS idx_readings_sensor ON readings(sensor_id);
  "

echo ""
echo "==> Setup complete. shared_buffers is intentionally set to 16MB (too small)."
echo ""
echo "Check hit rate:"
echo "  kubectl exec -n $NAMESPACE deploy/postgres-buf -- \\"
echo "    psql -U postgres -d bufdb -t -c \\"
echo "    \"SELECT round(blks_hit::numeric / nullif(blks_hit + blks_read, 0) * 100, 2) FROM pg_stat_database WHERE datname='bufdb';\""
echo ""
echo "Edit the ConfigMap to increase shared_buffers to 128MB:"
echo "  kubectl edit configmap postgres-buf-config -n $NAMESPACE"
echo ""
echo "Then restart:"
echo "  kubectl rollout restart deployment/postgres-buf -n $NAMESPACE"
