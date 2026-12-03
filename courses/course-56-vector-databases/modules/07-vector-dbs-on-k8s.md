# Module 7 — Vector DBs on Kubernetes

## Operational Concerns

Running a vector database on Kubernetes introduces the same concerns as any stateful workload: storage persistence, pod restart safety, horizontal scaling, backup/restore, and resource isolation. The difference from a standard database: vector indexes are memory-mapped or in-process RAM structures that must be rebuilt (or loaded from disk) on each pod restart.

## Qdrant StatefulSet

Qdrant exposes a REST API on port 6333 and a gRPC API on port 6334. It is best deployed as a **StatefulSet** so that each pod gets a stable identity and a dedicated PVC for its index data.

```yaml
# qdrant-statefulset.yaml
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
        image: qdrant/qdrant:v1.9.0          # never :latest
        ports:
        - containerPort: 6333
          name: http
        - containerPort: 6334
          name: grpc
        - containerPort: 6335
          name: p2p
        env:
        - name: QDRANT__STORAGE__STORAGE_PATH
          value: /qdrant/storage
        - name: QDRANT__STORAGE__SNAPSHOTS_PATH
          value: /qdrant/snapshots
        resources:
          requests:
            memory: "512Mi"
            cpu: "250m"
          limits:
            memory: "2Gi"
            cpu: "1000m"
        volumeMounts:
        - name: qdrant-storage
          mountPath: /qdrant/storage
        - name: qdrant-snapshots
          mountPath: /qdrant/snapshots
        livenessProbe:
          httpGet: { path: /healthz, port: 6333 }
          initialDelaySeconds: 30
          periodSeconds: 10
        readinessProbe:
          httpGet: { path: /readyz, port: 6333 }
          initialDelaySeconds: 10
          periodSeconds: 5
  volumeClaimTemplates:
  - metadata:
      name: qdrant-storage
    spec:
      accessModes: ["ReadWriteOnce"]
      storageClassName: standard
      resources:
        requests:
          storage: 5Gi
  - metadata:
      name: qdrant-snapshots
    spec:
      accessModes: ["ReadWriteOnce"]
      storageClassName: standard
      resources:
        requests:
          storage: 2Gi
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
  - name: grpc
    port: 6334
    targetPort: 6334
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
  - port: 6335
    name: p2p
```

**Key design choices**:
- Two PVCs per pod: one for index data, one for snapshots. Keeping snapshots on a separate volume means you can detach / back up the snapshot volume without touching the live index.
- `storageClassName: standard` works with kind (backed by hostPath). In production use a faster storage class (SSD-backed) — vector index traversal is I/O-bound when mmap is enabled.
- `QDRANT__STORAGE__STORAGE_PATH`: Qdrant stores collections as directories here. On pod restart, it loads existing collections from disk automatically.

## Qdrant Distributed Mode

For > 50M vectors or high QPS, deploy a Qdrant cluster. Sharding divides the collection across nodes; replication provides fault tolerance.

```python
client.recreate_collection(
    collection_name="documents",
    vectors_config=VectorParams(size=1536, distance=Distance.COSINE),
    shard_number=2,         # 2 shards across 2 nodes
    replication_factor=2,   # each shard replicated once
)
```

Requires Qdrant nodes to form a cluster via the peer-to-peer port (6335). The headless service enables DNS-based peer discovery: `qdrant-0.qdrant-headless.dojo-qdrant.svc.cluster.local`.

## Weaviate on Kubernetes

Weaviate's official Helm chart deploys as a StatefulSet:

```bash
helm repo add weaviate https://weaviate.github.io/weaviate-helm
helm install weaviate weaviate/weaviate \
  --namespace dojo-weaviate --create-namespace \
  --set image.tag=1.25.0 \
  --set replicas=1 \
  --set resources.requests.memory=1Gi \
  --set resources.limits.memory=2Gi \
  --set storage.size=5Gi
```

Weaviate stores its data in `/var/lib/weaviate` inside the pod. The PVC should be on SSD storage. On restart, Weaviate loads the LSM-tree segment files and rebuilds the HNSW in-memory index from persisted data — startup time is O(N) with the index size.

## pgvector with PVC

```yaml
# postgres-statefulset.yaml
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
        image: pgvector/pgvector:pg16          # official pgvector image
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
        volumeMounts:
        - name: pgdata
          mountPath: /var/lib/postgresql/data
        resources:
          requests:
            memory: "512Mi"
            cpu: "250m"
          limits:
            memory: "4Gi"
            cpu: "2000m"
  volumeClaimTemplates:
  - metadata:
      name: pgdata
    spec:
      accessModes: ["ReadWriteOnce"]
      resources:
        requests:
          storage: 10Gi
```

For pgvector's HNSW index to perform well, `shared_buffers` should be ~25% of available memory. Set this via a ConfigMap mounted as `postgresql.conf`:

```
shared_buffers = 1GB
work_mem = 256MB
maintenance_work_mem = 2GB
max_parallel_maintenance_workers = 4
```

## Backup and Restore Patterns

### Qdrant Snapshots

Qdrant's snapshot API creates a point-in-time consistent copy of a collection. Snapshots are tar.gz archives written to the snapshots volume.

```bash
# create snapshot via REST
kubectl -n dojo-qdrant exec deploy/qdrant-client -- \
  curl -s -X POST http://qdrant:6333/collections/documents/snapshots

# list snapshots
kubectl -n dojo-qdrant exec deploy/qdrant-client -- \
  curl -s http://qdrant:6333/collections/documents/snapshots

# restore: upload snapshot to a new collection
kubectl -n dojo-qdrant exec deploy/qdrant-client -- \
  curl -s -X POST http://qdrant:6333/collections/documents-restored/snapshots/upload?priority=snapshot \
  -H "Content-Type: multipart/form-data" \
  -F "snapshot=@/qdrant/snapshots/documents-123456.snapshot"
```

**Snapshot-based backup strategy**:
1. `POST /collections/{name}/snapshots` — Qdrant writes the file to `SNAPSHOTS_PATH`.
2. Copy the file to object storage (S3, GCS) using an init container or CronJob.
3. Restore: upload snapshot to target Qdrant instance, verify vector count matches.

### pgvector (pg_dump)

```bash
kubectl -n dojo-pgvector exec postgres-pgvector-0 -- \
  pg_dump -U pguser -Fc vectordb > vectordb.dump

# restore into a new pod
kubectl -n dojo-pgvector exec -i postgres-pgvector-0 -- \
  pg_restore -U pguser -d vectordb < vectordb.dump
```

For large indexes (> 100 GB), use `pg_basebackup` for physical backup instead.

### Weaviate Backup

Weaviate supports backup via REST (S3, GCS, filesystem):

```bash
curl -X POST http://weaviate:8080/v1/backups/filesystem \
  -H "Content-Type: application/json" \
  -d '{"id": "backup-20240101", "include": ["Document"]}'
```

## Resource Sizing Guidelines

| Database | Vectors | RAM (index) | RAM (vectors) | Storage |
|----------|---------|-------------|---------------|---------|
| pgvector HNSW | 1M × 1536d | 1.5 GB (M=16) | 6 GB raw | 10+ GB |
| Qdrant (RAM) | 1M × 1536d | 0.5 GB (M=16) | 6 GB | 10 GB |
| Qdrant (mmap) | 10M × 1536d | 2 GB (index) | disk | 65 GB |
| Weaviate | 1M × 1536d | 2 GB (index) | 6 GB | 15 GB |

Rule of thumb: provision 2× the data size in RAM for active workloads. Use mmap / on-disk indexes for cold collections.

## Liveness and Readiness Probes

Both Qdrant and Weaviate expose health endpoints. Never skip probes on a vector DB deployment — startup can take minutes for large indexes:

| Database | Liveness | Readiness |
|----------|----------|-----------|
| Qdrant | GET /healthz | GET /readyz |
| Weaviate | GET /v1/.well-known/live | GET /v1/.well-known/ready |
| pgvector | pg_isready | pg_isready |

Set `initialDelaySeconds` generously (60–300s for large indexes) on readiness probes to prevent traffic before the index loads.


## Debugging Vector DBs on Kubernetes

Vector database K8s failures are dominated by stateful storage issues and memory exhaustion—both have distinct signatures in pod events and metrics.

| Symptom | Likely cause | Fix |
|---------|--------------|-----|
| Pod stuck in `Pending` with `Unschedulable` | PVC not bound; no node has sufficient memory | Check PVC events; ensure StorageClass is set to `WaitForFirstConsumer` |
| Pod `OOMKilled` immediately after index load | HNSW index loaded into RAM; limit too low | Calculate `d × n × 4 bytes` for vectors + link overhead; set `limits.memory` accordingly |
| Qdrant pod keeps restarting on a fresh deployment | Readiness probe fires before index segments load | Set `initialDelaySeconds: 120`, `periodSeconds: 10` on readiness probe |
| Data lost after pod restart | PVC not mounted or emptyDir used instead of PV | Inspect `volumeMounts` in pod spec; verify PVC is `Bound` |
| StatefulSet rolling update hangs at pod 1/3 | Pod 0 never becomes ready due to readiness probe failure | Check pod logs and events; fix root cause before updating `maxUnavailable` |
| Weaviate cluster split-brain on node failure | Replication factor = 1; no quorum possible | Deploy 3+ Weaviate nodes; set `replicationFactor >= 2` |
| `kubectl exec` into pod works but ANN queries time out | Vector index not fully loaded; pod passed readiness check prematurely | Tighten readiness probe: use `/readyz` and increase `failureThreshold` |
| Backup CronJob fails silently | Qdrant snapshot API returns 200 but output not persisted | Check CronJob pod logs; ensure PVC or S3 credentials are mounted in job pod |

### Diagnose each

```bash
# Check pod memory usage vs limits
kubectl top pods -n vector-db --sort-by=memory

# Inspect PVC binding status
kubectl get pvc -n vector-db
kubectl describe pvc qdrant-storage-qdrant-0 -n vector-db

# Check pod events for OOMKill or probe failures
kubectl describe pod qdrant-0 -n vector-db | grep -A5 Events

# Verify Qdrant readiness from inside cluster
kubectl run debug --image=curlimages/curl --rm -it --restart=Never --   curl -s http://qdrant.vector-db.svc:6333/readyz

# Check Weaviate cluster status
kubectl exec -n vector-db weaviate-0 --   wget -qO- http://localhost:8080/v1/nodes | jq '.nodes[].status'
```

### Diagnose storage issues

```bash
# Confirm PV is provisioned and bound
kubectl get pv | grep qdrant

# Check if data directory exists inside pod
kubectl exec -n vector-db qdrant-0 -- ls -lh /qdrant/storage/collections/

# Verify snapshot CronJob ran and produced output
kubectl get jobs -n vector-db | grep snapshot
kubectl logs -n vector-db job/qdrant-snapshot-<timestamp>
```

## Checkpoint

You're ready for the next module when you can, without looking anything up:

1. A Qdrant StatefulSet has `volumeClaimTemplates` with `storageClassName: standard`. The pod is `Pending`. What is the first thing you check?
2. HNSW stores M bidirectional links per node. For M=16, d=1536, 1M vectors, estimate the minimum RAM needed just for the link structure.
3. Why must `initialDelaySeconds` be set generously on readiness probes for vector databases?
4. What is the difference between a liveness probe and a readiness probe in the context of a vector DB that takes 3 minutes to load its index?
5. A Qdrant rolling update hangs because pod 0 never becomes ready. What command gives you the most useful diagnostic information?
6. Weaviate `replicationFactor=1` means what for availability during a node failure?
7. How do you take a Qdrant snapshot and what does the snapshot contain?
8. What resource units should you use when setting memory limits for a vector DB pod, and how do you calculate them?
9. You delete a Qdrant pod and it restarts with an empty collection. What is the most likely misconfiguration?

➡ Next: Module 8 — Production Embedding Pipelines (`08-production-embedding-pipelines.md`)