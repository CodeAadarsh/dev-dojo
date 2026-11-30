#!/usr/bin/env bash
set -euo pipefail

NS="dojo-pgvector"

# --- create namespace ---
kubectl get ns "$NS" >/dev/null 2>&1 || kubectl create ns "$NS"

# --- secret for postgres password ---
kubectl -n "$NS" get secret postgres-secret >/dev/null 2>&1 || \
  kubectl -n "$NS" create secret generic postgres-secret \
    --from-literal=password=pgpass

# --- StatefulSet ---
kubectl -n "$NS" apply -f - << 'EOF'
apiVersion: apps/v1
kind: StatefulSet
metadata:
  name: postgres-pgvector
  namespace: dojo-pgvector
spec:
  serviceName: postgres-pgvector-headless
  replicas: 1
  selector:
    matchLabels:
      app: postgres-pgvector
  template:
    metadata:
      labels:
        app: postgres-pgvector
    spec:
      containers:
      - name: postgres
        image: pgvector/pgvector:pg16
        env:
        - name: POSTGRES_DB
          value: vectordb
        - name: POSTGRES_USER
          value: pguser
        - name: POSTGRES_PASSWORD
          valueFrom:
            secretKeyRef:
              name: postgres-secret
              key: password
        ports:
        - containerPort: 5432
        resources:
          requests:
            memory: "256Mi"
            cpu: "250m"
          limits:
            memory: "1Gi"
            cpu: "1000m"
        readinessProbe:
          exec:
            command: ["pg_isready", "-U", "pguser", "-d", "vectordb"]
          initialDelaySeconds: 10
          periodSeconds: 5
---
apiVersion: v1
kind: Service
metadata:
  name: postgres-pgvector
  namespace: dojo-pgvector
spec:
  selector:
    app: postgres-pgvector
  ports:
  - port: 5432
    targetPort: 5432
---
apiVersion: v1
kind: Service
metadata:
  name: postgres-pgvector-headless
  namespace: dojo-pgvector
spec:
  clusterIP: None
  selector:
    app: postgres-pgvector
  ports:
  - port: 5432
EOF

echo "Waiting for postgres-pgvector-0 to be ready..."
kubectl -n "$NS" wait pod/postgres-pgvector-0 \
  --for=condition=Ready --timeout=120s

# --- seed the database ---
kubectl -n "$NS" exec postgres-pgvector-0 -- \
  psql -U pguser -d vectordb -c "CREATE EXTENSION IF NOT EXISTS vector;"

# Create table and seed 5000 rows using generate_series + random vectors
kubectl -n "$NS" exec postgres-pgvector-0 -- \
  psql -U pguser -d vectordb << 'SQLEOF'
CREATE TABLE IF NOT EXISTS documents (
  id      SERIAL PRIMARY KEY,
  content TEXT NOT NULL,
  embedding vector(384)
);

DO $$
DECLARE
  i INT;
  vec_str TEXT;
  vals FLOAT[];
  j INT;
BEGIN
  IF (SELECT COUNT(*) FROM documents) >= 5000 THEN
    RAISE NOTICE 'Already seeded';
    RETURN;
  END IF;
  FOR i IN 1..5000 LOOP
    vals := ARRAY[]::FLOAT[];
    FOR j IN 1..384 LOOP
      vals := array_append(vals, (random() * 2 - 1)::FLOAT);
    END LOOP;
    vec_str := '[' || array_to_string(vals, ',') || ']';
    INSERT INTO documents (content, embedding)
    VALUES ('document ' || i, vec_str::vector);
  END LOOP;
END;
$$;
SQLEOF

echo ""
echo "Setup complete. Postgres with pgvector is running in namespace: $NS"
echo "Connect: kubectl -n $NS exec -it sts/postgres-pgvector -- psql -U pguser -d vectordb"
echo ""
echo "Your task: CREATE INDEX on the embedding column using ivfflat + vector_cosine_ops"
