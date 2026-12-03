#!/usr/bin/env bash
set -euo pipefail

NAMESPACE="dojo-wal-recovery"
WORK_DIR="$HOME/.kube-dojo-work/database-storage-engines/03-wal-crash-recovery"
mkdir -p "$WORK_DIR"

echo "==> Setting up: WAL Crash Recovery"

kubectl create namespace "$NAMESPACE" --dry-run=client -o yaml | kubectl apply -f -

kubectl apply -f - << 'EOF'
apiVersion: v1
kind: PersistentVolumeClaim
metadata:
  name: postgres-wal-pvc
  namespace: dojo-wal-recovery
spec:
  accessModes:
    - ReadWriteOnce
  resources:
    requests:
      storage: 1Gi
EOF

kubectl apply -f - << 'EOF'
apiVersion: apps/v1
kind: Deployment
metadata:
  name: postgres-wal
  namespace: dojo-wal-recovery
  labels:
    app: postgres-wal
spec:
  replicas: 1
  selector:
    matchLabels:
      app: postgres-wal
  template:
    metadata:
      labels:
        app: postgres-wal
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
          value: recoverydb
        - name: PGDATA
          value: /var/lib/postgresql/data/pgdata
        ports:
        - containerPort: 5432
        volumeMounts:
        - name: pgdata
          mountPath: /var/lib/postgresql/data
        readinessProbe:
          exec:
            command: ["pg_isready", "-U", "postgres", "-d", "recoverydb"]
          initialDelaySeconds: 5
          periodSeconds: 3
      volumes:
      - name: pgdata
        persistentVolumeClaim:
          claimName: postgres-wal-pvc
EOF

echo "==> Waiting for initial postgres pod to be ready..."
kubectl wait --for=condition=Ready pod -l app=postgres-wal -n "$NAMESPACE" --timeout=90s

echo "==> Inserting 100 committed rows..."
kubectl exec -n "$NAMESPACE" deploy/postgres-wal -- \
  psql -U postgres -d recoverydb -c "
    CREATE TABLE IF NOT EXISTS events (
      id SERIAL PRIMARY KEY,
      payload TEXT NOT NULL,
      created_at TIMESTAMPTZ DEFAULT NOW()
    );
    INSERT INTO events (payload)
      SELECT 'committed-event-' || g FROM generate_series(1, 100) AS g;
  "

echo "==> Starting uncommitted transaction (will be in-flight at crash)..."
kubectl exec -n "$NAMESPACE" deploy/postgres-wal -- \
  psql -U postgres -d recoverydb -c "
    BEGIN;
    INSERT INTO events (payload)
      SELECT 'uncommitted-event-' || g FROM generate_series(101, 150) AS g;
    SELECT pg_sleep(60);
  " 2>/dev/null &
sleep 2

echo "==> Simulating crash: deleting the pod (Deployment will restart it)..."
POD_NAME=$(kubectl get pod -n "$NAMESPACE" -l app=postgres-wal -o name | head -1)
kubectl delete "$POD_NAME" -n "$NAMESPACE" --force --grace-period=0

echo "==> Waiting for new pod to start (WAL replay happens automatically)..."
sleep 5
kubectl wait --for=condition=Ready pod -l app=postgres-wal -n "$NAMESPACE" --timeout=120s

echo ""
echo "==> Setup complete. The pod restarted and WAL replay ran automatically."
echo ""
echo "Query the row count:"
echo "  kubectl exec -n $NAMESPACE deploy/postgres-wal -- \\"
echo "    psql -U postgres -d recoverydb -t -c 'SELECT COUNT(*) FROM events;'"
echo ""
echo "Write your answer to $WORK_DIR/answers.txt:"
echo "  echo 'recovered_row_count=N' > $WORK_DIR/answers.txt"
