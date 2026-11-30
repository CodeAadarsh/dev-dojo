#!/usr/bin/env bash
set -euo pipefail

NAMESPACE="dojo-pitr"

echo "==> Setting up: WAL Archiving & PITR"

kubectl create namespace "$NAMESPACE" --dry-run=client -o yaml | kubectl apply -f -

kubectl apply -f - << 'EOF'
apiVersion: v1
kind: PersistentVolumeClaim
metadata:
  name: pitr-data-pvc
  namespace: dojo-pitr
spec:
  accessModes:
    - ReadWriteOnce
  resources:
    requests:
      storage: 2Gi
---
apiVersion: v1
kind: PersistentVolumeClaim
metadata:
  name: pitr-archive-pvc
  namespace: dojo-pitr
spec:
  accessModes:
    - ReadWriteOnce
  resources:
    requests:
      storage: 1Gi
EOF

kubectl apply -f - << 'EOF'
apiVersion: v1
kind: ConfigMap
metadata:
  name: pitr-postgres-conf
  namespace: dojo-pitr
data:
  postgresql.conf: |
    wal_level = replica
    archive_mode = on
    archive_command = 'cp %p /var/lib/postgresql/wal-archive/%f && echo "archived %f"'
    archive_timeout = 10
    max_connections = 20
    listen_addresses = '*'
    shared_buffers = 64MB
EOF

kubectl apply -f - << 'EOF'
apiVersion: apps/v1
kind: Deployment
metadata:
  name: postgres-pitr
  namespace: dojo-pitr
  labels:
    app: postgres-pitr
spec:
  replicas: 1
  selector:
    matchLabels:
      app: postgres-pitr
  template:
    metadata:
      labels:
        app: postgres-pitr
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
          value: pitrdb
        - name: PGDATA
          value: /var/lib/postgresql/data/pgdata
        args:
        - postgres
        - -c
        - config_file=/etc/postgresql/postgresql.conf
        ports:
        - containerPort: 5432
        volumeMounts:
        - name: pgdata
          mountPath: /var/lib/postgresql/data
        - name: wal-archive
          mountPath: /var/lib/postgresql/wal-archive
        - name: pg-config
          mountPath: /etc/postgresql
        readinessProbe:
          exec:
            command: ["pg_isready", "-U", "postgres", "-d", "pitrdb"]
          initialDelaySeconds: 8
          periodSeconds: 3
      volumes:
      - name: pgdata
        persistentVolumeClaim:
          claimName: pitr-data-pvc
      - name: wal-archive
        persistentVolumeClaim:
          claimName: pitr-archive-pvc
      - name: pg-config
        configMap:
          name: pitr-postgres-conf
EOF

echo "==> Waiting for postgres pod to be ready..."
kubectl wait --for=condition=Ready pod -l app=postgres-pitr -n "$NAMESPACE" --timeout=120s

echo "==> Creating milestones table and inserting pre-PITR rows..."
kubectl exec -n "$NAMESPACE" deploy/postgres-pitr -- \
  psql -U postgres -d pitrdb -c "
    CREATE TABLE IF NOT EXISTS milestones (
      id SERIAL PRIMARY KEY,
      label TEXT NOT NULL,
      inserted_at TIMESTAMPTZ DEFAULT NOW()
    );
    INSERT INTO milestones (label)
      SELECT 'before-pitr' FROM generate_series(1, 100);
    SELECT pg_switch_wal();
  "

echo "==> Waiting for archive_timeout to flush WAL segments (15s)..."
sleep 15

echo "==> Recording PITR target timestamp..."
TARGET_TIME=$(kubectl exec -n "$NAMESPACE" deploy/postgres-pitr -- \
  psql -U postgres -d pitrdb -t -A -c "SELECT NOW();" 2>/dev/null | tr -d '[:space:]')

echo "==> TARGET_TIME: $TARGET_TIME"

kubectl exec -n "$NAMESPACE" deploy/postgres-pitr -- \
  psql -U postgres -d pitrdb -c "
    SELECT pg_switch_wal();
  "

sleep 5

echo "==> Inserting post-PITR rows (should NOT exist after recovery)..."
kubectl exec -n "$NAMESPACE" deploy/postgres-pitr -- \
  psql -U postgres -d pitrdb -c "
    INSERT INTO milestones (label)
      SELECT 'after-pitr' FROM generate_series(1, 50);
    SELECT pg_switch_wal();
  "

sleep 5

WORK_DIR="$HOME/.kube-dojo-work/database-storage-engines/08-wal-archiving-pitr"
mkdir -p "$WORK_DIR"
printf '%s' "$TARGET_TIME" > "$WORK_DIR/target_time.txt"

echo ""
echo "==> Setup complete."
echo ""
echo "TARGET TIME for PITR: $TARGET_TIME"
echo "(Also saved to $WORK_DIR/target_time.txt)"
echo ""
echo "To perform PITR, inside the pod:"
echo "  1. Create recovery.signal in PGDATA"
echo "  2. Add recovery_target_time and restore_command to postgresql.conf"
echo "  3. Restart the deployment"
echo ""
echo "Full instructions in brief.md"
