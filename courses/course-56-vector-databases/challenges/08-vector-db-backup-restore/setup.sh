#!/usr/bin/env bash
set -euo pipefail

NS="dojo-qdrant-restore"

kubectl get ns "$NS" >/dev/null 2>&1 || kubectl create ns "$NS"

kubectl -n "$NS" apply -f - << 'EOF'
apiVersion: apps/v1
kind: StatefulSet
metadata:
  name: qdrant
  namespace: dojo-qdrant-restore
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
        env:
        - name: QDRANT__STORAGE__STORAGE_PATH
          value: /qdrant/storage
        - name: QDRANT__STORAGE__SNAPSHOTS_PATH
          value: /qdrant/snapshots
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
  namespace: dojo-qdrant-restore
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
  namespace: dojo-qdrant-restore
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

# Seed 500 vectors into the 'source' collection
kubectl -n "$NS" exec qdrant-0 -- sh -c '
set -e

curl -sf -X PUT http://localhost:6333/collections/source \
  -H "Content-Type: application/json" \
  -d "{\"vectors\": {\"size\": 128, \"distance\": \"Cosine\"}}"

python3 - << PYEOF
import json, urllib.request, random, math

random.seed(55)

def rand_vec(dim=128):
    v = [random.gauss(0, 1) for _ in range(dim)]
    n = math.sqrt(sum(x*x for x in v))
    return [x/n for x in v]

points = [{"id": i+1, "vector": rand_vec(), "payload": {"idx": i}} for i in range(500)]

batch_size = 100
for start in range(0, len(points), batch_size):
    batch = points[start:start+batch_size]
    body = json.dumps({"points": batch}).encode()
    req = urllib.request.Request(
        "http://localhost:6333/collections/source/points",
        data=body,
        method="PUT",
        headers={"Content-Type": "application/json"},
    )
    urllib.request.urlopen(req)

print("Seeded 500 vectors into source collection")
PYEOF
'

echo ""
echo "Qdrant is running in namespace: $NS"
echo "Collection 'source' has 500 vectors"
echo ""
echo "Your task:"
echo "  1. Create a snapshot: kubectl -n $NS exec qdrant-0 -- curl -s -X POST http://localhost:6333/collections/source/snapshots"
echo "  2. Find the snapshot filename in /qdrant/snapshots/source/"
echo "  3. Upload/restore to 'restored' collection"
echo "  4. Verify count is 500"
