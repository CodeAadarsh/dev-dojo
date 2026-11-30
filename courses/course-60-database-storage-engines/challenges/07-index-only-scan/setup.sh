#!/usr/bin/env bash
set -euo pipefail

NAMESPACE="dojo-index-scan"

echo "==> Setting up: Index-Only Scan"

kubectl create namespace "$NAMESPACE" --dry-run=client -o yaml | kubectl apply -f -

kubectl apply -f - << 'EOF'
apiVersion: apps/v1
kind: Deployment
metadata:
  name: postgres-idx
  namespace: dojo-index-scan
  labels:
    app: postgres-idx
spec:
  replicas: 1
  selector:
    matchLabels:
      app: postgres-idx
  template:
    metadata:
      labels:
        app: postgres-idx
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
          value: idxdb
        ports:
        - containerPort: 5432
        readinessProbe:
          exec:
            command: ["pg_isready", "-U", "postgres", "-d", "idxdb"]
          initialDelaySeconds: 5
          periodSeconds: 3
EOF

echo "==> Waiting for postgres pod..."
kubectl wait --for=condition=Ready pod -l app=postgres-idx -n "$NAMESPACE" --timeout=90s

echo "==> Creating events table with 50,000 rows and partial index..."
kubectl exec -n "$NAMESPACE" deploy/postgres-idx -- \
  psql -U postgres -d idxdb -c "
    CREATE TABLE IF NOT EXISTS events (
      id SERIAL PRIMARY KEY,
      user_id INTEGER NOT NULL,
      event_type TEXT NOT NULL,
      occurred_at TIMESTAMPTZ NOT NULL,
      metadata JSONB
    );

    INSERT INTO events (user_id, event_type, occurred_at, metadata)
      SELECT
        (random() * 10000)::int + 1,
        CASE (g % 5)
          WHEN 0 THEN 'click'
          WHEN 1 THEN 'view'
          WHEN 2 THEN 'purchase'
          WHEN 3 THEN 'signup'
          ELSE 'logout'
        END,
        '2024-01-01'::timestamptz + (g * interval '1 minute'),
        '{\"source\": \"web\"}'::jsonb
      FROM generate_series(1, 50000) AS g;

    -- Partial index that does NOT cover user_id and event_type
    CREATE INDEX idx_events_occurred ON events(occurred_at);
  "

echo ""
echo "==> Setup complete. The existing index idx_events_occurred only covers occurred_at."
echo ""
echo "Current plan (should show Index Scan, not Index Only Scan):"
echo "  kubectl exec -n $NAMESPACE deploy/postgres-idx -- \\"
echo "    psql -U postgres -d idxdb -c \\"
echo "    \"EXPLAIN SELECT user_id, event_type, occurred_at FROM events\""
echo "    \"WHERE occurred_at BETWEEN '2024-01-01' AND '2024-01-31';\""
echo ""
echo "Create a covering index to enable Index Only Scan:"
echo "  kubectl exec -n $NAMESPACE deploy/postgres-idx -- \\"
echo "    psql -U postgres -d idxdb -c \\"
echo "    \"CREATE INDEX idx_events_covering ON events(occurred_at, user_id, event_type);\""
