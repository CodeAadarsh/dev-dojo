#!/usr/bin/env bash
set -euo pipefail

NAMESPACE="dojo-mvcc-vacuum"

echo "==> Setting up: MVCC Dead Tuple Bloat"

kubectl create namespace "$NAMESPACE" --dry-run=client -o yaml | kubectl apply -f -

kubectl apply -f - << 'EOF'
apiVersion: apps/v1
kind: Deployment
metadata:
  name: postgres-mvcc
  namespace: dojo-mvcc-vacuum
  labels:
    app: postgres-mvcc
spec:
  replicas: 1
  selector:
    matchLabels:
      app: postgres-mvcc
  template:
    metadata:
      labels:
        app: postgres-mvcc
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
          value: mvccdb
        ports:
        - containerPort: 5432
        readinessProbe:
          exec:
            command: ["pg_isready", "-U", "postgres", "-d", "mvccdb"]
          initialDelaySeconds: 5
          periodSeconds: 3
EOF

echo "==> Waiting for postgres pod..."
kubectl wait --for=condition=Ready pod -l app=postgres-mvcc -n "$NAMESPACE" --timeout=90s

echo "==> Creating table and inserting 1000 rows..."
kubectl exec -n "$NAMESPACE" deploy/postgres-mvcc -- \
  psql -U postgres -d mvccdb -c "
    CREATE TABLE IF NOT EXISTS counters (
      id INTEGER PRIMARY KEY,
      val INTEGER NOT NULL
    );
    INSERT INTO counters SELECT g, 0 FROM generate_series(1, 1000) AS g
      ON CONFLICT DO NOTHING;
  "

echo "==> Disabling autovacuum on the table..."
kubectl exec -n "$NAMESPACE" deploy/postgres-mvcc -- \
  psql -U postgres -d mvccdb -c "
    ALTER TABLE counters SET (autovacuum_enabled = false);
  "

echo "==> Generating dead tuple bloat (500 updates per row = 500,000 UPDATEs)..."
echo "    This may take 60-90 seconds..."
kubectl exec -n "$NAMESPACE" deploy/postgres-mvcc -- \
  psql -U postgres -d mvccdb -c "
    DO \$\$
    DECLARE i INTEGER;
    BEGIN
      FOR i IN 1..500 LOOP
        UPDATE counters SET val = i;
      END LOOP;
    END;
    \$\$;
  "

echo ""
echo "==> Setup complete. Dead tuples generated."
echo ""
echo "Check bloat:"
echo "  kubectl exec -n $NAMESPACE deploy/postgres-mvcc -- \\"
echo "    psql -U postgres -d mvccdb -t -c \\"
echo "    \"SELECT n_live_tup, n_dead_tup FROM pg_stat_all_tables WHERE relname='counters';\""
echo ""
echo "Then run VACUUM ANALYZE to fix it:"
echo "  kubectl exec -n $NAMESPACE deploy/postgres-mvcc -- \\"
echo "    psql -U postgres -d mvccdb -c 'VACUUM ANALYZE counters;'"
