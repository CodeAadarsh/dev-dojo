#!/usr/bin/env bash
set -euo pipefail

NS="dojo-qdrant"

kubectl get ns "$NS" >/dev/null 2>&1 || kubectl create ns "$NS"

kubectl -n "$NS" apply -f - << 'EOF'
apiVersion: apps/v1
kind: StatefulSet
metadata:
  name: qdrant
  namespace: dojo-qdrant
spec:
  serviceName: qdrant-headless
  replicas: 1
  selector:
    matchLabels:
      app: qdrant
  template:
    metadata:
      labels:
        app: qdrant
    spec:
      containers:
      - name: qdrant
        image: qdrant/qdrant:v1.9.0
        ports:
        - containerPort: 6333
          name: http
        - containerPort: 6334
          name: grpc
        env:
        - name: QDRANT__STORAGE__STORAGE_PATH
          value: /qdrant/storage
        resources:
          requests:
            memory: "256Mi"
            cpu: "250m"
          limits:
            memory: "1Gi"
            cpu: "1000m"
        readinessProbe:
          httpGet:
            path: /readyz
            port: 6333
          initialDelaySeconds: 10
          periodSeconds: 5
---
apiVersion: v1
kind: Service
metadata:
  name: qdrant
  namespace: dojo-qdrant
spec:
  selector:
    app: qdrant
  ports:
  - name: http
    port: 6333
    targetPort: 6333
---
apiVersion: v1
kind: Service
metadata:
  name: qdrant-headless
  namespace: dojo-qdrant
spec:
  clusterIP: None
  selector:
    app: qdrant
  ports:
  - port: 6333
    name: http
EOF

echo "Waiting for qdrant-0 to be ready..."
kubectl -n "$NS" wait pod/qdrant-0 --for=condition=Ready --timeout=120s

# Seed the collection via REST using kubectl exec
kubectl -n "$NS" exec qdrant-0 -- sh -c '
set -e

# Create collection with 128-dim vectors
curl -sf -X PUT http://localhost:6333/collections/corpus \
  -H "Content-Type: application/json" \
  -d "{\"vectors\": {\"size\": 128, \"distance\": \"Cosine\"}}"

# Create payload index on category
curl -sf -X PUT http://localhost:6333/collections/corpus/index \
  -H "Content-Type: application/json" \
  -d "{\"field_name\": \"category\", \"field_schema\": \"keyword\"}"

# Seed 1000 points via Python using only stdlib
python3 - << PYEOF
import json, urllib.request, random, math

random.seed(42)
categories = ["production", "staging", "dev", "test"]

def rand_vec(dim=128):
    v = [random.gauss(0, 1) for _ in range(dim)]
    n = math.sqrt(sum(x*x for x in v))
    return [x/n for x in v]

points = []
for i in range(1000):
    cat = categories[i % 4]  # 250 of each category
    points.append({
        "id": i + 1,
        "vector": rand_vec(),
        "payload": {"category": cat, "index": i}
    })

batch_size = 100
for start in range(0, len(points), batch_size):
    batch = points[start:start+batch_size]
    body = json.dumps({"points": batch}).encode()
    req = urllib.request.Request(
        "http://localhost:6333/collections/corpus/points",
        data=body,
        method="PUT",
        headers={"Content-Type": "application/json"},
    )
    urllib.request.urlopen(req)

print("Seeded 1000 points (250 per category)")
PYEOF
'

echo ""
echo "Qdrant is running in namespace: $NS"
echo "Collection 'corpus' has 1000 vectors with payload field 'category'"
echo "Categories: production (250), staging (250), dev (250), test (250)"
echo ""
echo "Your task: write filter_search.py, copy it into the pod, run it."
echo "  kubectl cp filter_search.py $NS/qdrant-0:/tmp/filter_search.py"
echo "  kubectl -n $NS exec qdrant-0 -- python3 /tmp/filter_search.py"
