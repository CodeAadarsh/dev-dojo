# Module 4 — Qdrant & Weaviate

## Qdrant

Qdrant is an open-source vector database written in Rust. Its architecture centres on **collections** of **points**, where each point has: a numeric ID, a vector (or multiple named vectors), and a JSON payload.

### Collection Configuration

```python
from qdrant_client import QdrantClient
from qdrant_client.models import Distance, VectorParams, HnswConfigDiff, OptimizersConfigDiff

client = QdrantClient(url="http://localhost:6333")

client.recreate_collection(
    collection_name="documents",
    vectors_config=VectorParams(
        size=1536,
        distance=Distance.COSINE,
        on_disk=False,          # keep in RAM (faster); True → mmap to disk
    ),
    hnsw_config=HnswConfigDiff(
        m=16,
        ef_construct=128,
        full_scan_threshold=10_000,  # below this count use exact scan
        on_disk=False,
    ),
    optimizers_config=OptimizersConfigDiff(
        indexing_threshold=20_000,  # vectors added before this count not yet indexed
        memmap_threshold=200_000,   # above this, switch to mmap
    ),
)
```

**on_disk** at the vector level enables mmap-based storage — vectors are paged in from disk on demand. This reduces RAM usage at the cost of p99 latency increasing when the working set doesn't fit in OS page cache.

### Payload Filtering

Qdrant indexes scalar payloads with dedicated data structures (BM25 for text, integers for numeric range, keyword for exact match). Filtered search combines the payload index with the HNSW graph traversal — unlike pgvector where you must pre-filter via SQL.

```python
from qdrant_client.models import Filter, FieldCondition, MatchValue, Range

results = client.search(
    collection_name="documents",
    query_vector=query_embedding,
    query_filter=Filter(
        must=[
            FieldCondition(key="category", match=MatchValue(value="production")),
            FieldCondition(key="year",     range=Range(gte=2023)),
        ]
    ),
    limit=10,
    with_payload=True,
)
```

Create a payload index for fields used in frequent filters:

```python
from qdrant_client.models import PayloadSchemaType

client.create_payload_index(
    collection_name="documents",
    field_name="category",
    field_schema=PayloadSchemaType.KEYWORD,
)
```

Without a payload index, filtered search falls back to a full scan of the payload store.

### Sparse Vectors (Qdrant ≥ 1.7)

Qdrant supports sparse vectors natively for BM25-style retrieval (see Module 6):

```python
from qdrant_client.models import SparseVectorParams, SparseIndexParams

client.recreate_collection(
    collection_name="documents",
    vectors_config={},
    sparse_vectors_config={
        "text": SparseVectorParams(
            index=SparseIndexParams(on_disk=False)
        )
    },
)
```

### Named Vectors (Multi-Vector Points)

One point can carry multiple named embeddings — useful for indexing both a dense semantic vector and a sparse BM25 vector from the same document:

```python
from qdrant_client.models import NamedVector

client.recreate_collection(
    collection_name="documents",
    vectors_config={
        "dense": VectorParams(size=1536, distance=Distance.COSINE),
        "thumbnail": VectorParams(size=512,  distance=Distance.COSINE),
    },
)

# upsert
client.upsert(
    collection_name="documents",
    points=[
        PointStruct(
            id=1,
            vector={"dense": dense_emb, "thumbnail": img_emb},
            payload={"title": "...", "category": "ai"},
        )
    ],
)

# search by a specific named vector
client.search(
    collection_name="documents",
    query_vector=NamedVector(name="dense", vector=query_emb),
    limit=5,
)
```

### Batch Upsert Performance

```python
import numpy as np
from qdrant_client.models import Batch

# batch upsert is ~10× faster than individual upsert calls
batch_size = 256
ids   = list(range(len(vectors)))
vecs  = vectors.tolist()

for start in range(0, len(ids), batch_size):
    client.upsert(
        collection_name="documents",
        points=Batch(
            ids=ids[start:start+batch_size],
            vectors=vecs[start:start+batch_size],
            payloads=payloads[start:start+batch_size],
        ),
    )
```

Benchmarks (1 M × 1536d, Qdrant 1.9, 8-core CPU): batch_size=256 → ~3,200 vectors/s. Single-point upsert: ~400 vectors/s.

### Qdrant REST API (useful inside Kubernetes without Python client)

```bash
# collection info
curl http://qdrant:6333/collections/documents | python3 -m json.tool

# count
curl http://qdrant:6333/collections/documents/points/count \
  -H 'Content-Type: application/json' -d '{"exact": false}'

# search
curl http://qdrant:6333/collections/documents/points/search \
  -H 'Content-Type: application/json' \
  -d '{"vector": [...], "limit": 5, "with_payload": true}'
```

## Weaviate

Weaviate is an open-source vector database with a GraphQL API, schema-first design, and built-in module support for embedding generation (text2vec-openai, text2vec-cohere, etc.).

### Schema and Classes

Weaviate organises vectors into **classes** (analogous to tables). The schema defines properties and the vector index configuration:

```python
import weaviate

client = weaviate.Client("http://localhost:8080")

class_obj = {
    "class": "Document",
    "properties": [
        {"name": "content",  "dataType": ["text"]},
        {"name": "category", "dataType": ["text"]},
        {"name": "year",     "dataType": ["int"]},
    ],
    "vectorIndexType": "hnsw",
    "vectorIndexConfig": {
        "distance":        "cosine",
        "ef":              128,          # ef_search
        "efConstruction":  256,
        "maxConnections":  32,           # M parameter
    },
    "vectorizer": "none",               # bring your own embeddings
}

client.schema.create_class(class_obj)
```

### Batch Import

```python
with client.batch as batch:
    batch.batch_size = 256
    for i, (emb, payload) in enumerate(zip(embeddings, payloads)):
        batch.add_data_object(
            data_object={"content": payload["content"], "category": payload["category"]},
            class_name="Document",
            vector=emb.tolist(),
        )
```

### Hybrid Search

```python
result = (
    client.query
    .get("Document", ["content", "category"])
    .with_hybrid(query="Kubernetes scheduling", vector=query_emb, alpha=0.5)
    .with_limit(10)
    .do()
)
```

`alpha=1.0` → pure dense; `alpha=0.0` → pure BM25; `alpha=0.5` → equal weight.

### Multi-Tenancy (Weaviate ≥ 1.20)

Multi-tenancy isolates data per tenant in the same class without schema duplication. Each tenant has its own HNSW index.

```python
# enable multi-tenancy at class creation
class_obj["multiTenancyConfig"] = {"enabled": True}
client.schema.create_class(class_obj)

# add tenants
client.schema.add_class_tenants("Document", [
    {"name": "tenant-a", "activityStatus": "HOT"},
    {"name": "tenant-b", "activityStatus": "HOT"},
    {"name": "tenant-c", "activityStatus": "HOT"},
])

# insert into a tenant
client.data_object.create(
    data_object={"content": "...", "category": "ai"},
    class_name="Document",
    tenant="tenant-a",
    vector=emb,
)

# query within a tenant
result = (
    client.query
    .get("Document", ["content"])
    .with_tenant("tenant-a")
    .with_near_vector({"vector": query_emb})
    .with_limit(5)
    .do()
)
```

**Tenant activity status**: HOT = in RAM; COLD = on disk (paged out). Switch inactive tenants to COLD to reclaim memory:

```python
client.schema.update_class_tenants("Document", [
    {"name": "tenant-b", "activityStatus": "COLD"}
])
```

### Weaviate v4 Client (Python)

Weaviate 1.24+ ships a rewritten v4 Python client with a different API:

```python
import weaviate, weaviate.classes as wvc

client = weaviate.connect_to_local()
collection = client.collections.get("Document")

# query
results = collection.query.near_vector(
    near_vector=query_emb,
    limit=10,
    filters=wvc.query.Filter.by_property("category").equal("production"),
)
```

## Qdrant vs Weaviate Decision Guide

| Concern | Qdrant | Weaviate |
|---------|--------|----------|
| Primary API | REST + gRPC | GraphQL + REST |
| Schema | Schemaless payload | Schema-first classes |
| Sparse vectors | Yes (1.7+) | No (hybrid via BM25 module) |
| Multi-tenancy | Yes (1.1+) | Yes (1.20+) |
| Distributed | Sharding + replication | Replication, sharding in 1.25+ |
| Built-in embeddings | No (bring your own) | Vectorizer modules (OpenAI, Cohere, etc.) |
| Resource footprint | Lower (Rust) | Higher (JVM) |
| Kubernetes operators | Helm chart, StatefulSet | Helm chart, Weaviate Operator |
| gRPC | Yes | Yes (1.21+) |


## Debugging Qdrant and Weaviate

Qdrant and Weaviate failures split into two categories: incorrect query results from misconfigured filters or vector names, and operational failures from resource exhaustion.

| Symptom | Likely cause | Fix |
|---------|--------------|-----|
| Qdrant payload filter returns 0 results despite matching data | Filter field name case mismatch or wrong `MatchValue` type | Use `qdrant_client.models.Filter` exactly; verify JSON payload keys |
| Weaviate `near_vector` returns stale results | Weaviate's vector cache not invalidated after update | Disable cache in dev; version objects with timestamps |
| Qdrant collection creation fails with gRPC error | Server not yet ready; `initialDelaySeconds` on readiness probe too short | Retry with exponential backoff; check `/readyz` endpoint |
| Weaviate object insert rejected: schema violation | Property type mismatch (e.g., string into int field) | Fix client-side type coercion; run `client.schema.get()` to inspect |
| ANN search latency spikes after bulk upsert | Index optimisation running post-bulk-load | Use `optimizers_config.indexing_threshold = 0` during load, re-enable after |
| Qdrant multi-tenant query returns cross-tenant results | Missing tenant filter on query | Always include `must=[FieldCondition(key="tenant_id", ...)]` |
| Weaviate vectorizer module errors out | API key for external model (OpenAI, Cohere) not in env | Set `X-OpenAI-Api-Key` header or env var per module docs |
| Qdrant disk-index segment not loading on restart | mmap file missing or corrupted after unclean shutdown | Restore from snapshot; run `qdrant-recovery` if available |

### Diagnose each

```bash
# Qdrant: check collection status and segment health
curl http://localhost:6333/collections/my_collection | jq '.result.status'
curl http://localhost:6333/collections/my_collection | jq '.result.segments_count'

# Qdrant: inspect a point's payload
curl -X POST http://localhost:6333/collections/my_collection/points   -H 'Content-Type: application/json'   -d '{"ids": [42], "with_payload": true, "with_vector": false}' | jq .

# Weaviate: check cluster health and schema
curl http://localhost:8080/v1/.well-known/ready
curl http://localhost:8080/v1/schema | jq '.classes[].class'

# Weaviate: inspect a specific object
curl "http://localhost:8080/v1/objects/Document/<uuid>" | jq .
```

## Checkpoint

You're ready for the next module when you can, without looking anything up:

1. Qdrant uses named vectors for multi-vector search. What must match between collection creation and query time for named vectors to work?
2. What is the purpose of `optimizers_config.indexing_threshold` and why would you set it to 0 during a bulk load?
3. In Weaviate, what is the difference between a `vectorizer` module and a `reranker` module?
4. How does Qdrant's multi-tenancy model work, and what filter must every tenant query include?
5. Compare Qdrant's payload filter architecture to pgvector's approach to filtered vector search.
6. Weaviate uses GraphQL as its primary query API while Qdrant uses REST+gRPC. What is the operational implication for client library support?
7. What does `hnsw_config.on_disk` do in Qdrant, and when would you enable it?
8. A Qdrant pod restarts and takes 5 minutes to become ready. What is the likely cause and how do you configure probes appropriately?
9. When would you choose Weaviate's built-in vectorizer modules over bringing your own embeddings?

➡ Next: Module 5 — RAG Architecture (`05-rag-architecture.md`)