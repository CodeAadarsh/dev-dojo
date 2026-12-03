# Module 8 — Production Embedding Pipelines

## Architecture Overview

A production embedding pipeline converts raw content into vectors that live in a vector database. The two modes are:

**Batch (offline)**: a scheduled job or stream processor embeds large volumes of documents, writes them to the vector DB. Used for initial indexing and periodic re-indexing.

**Real-time (online)**: incoming documents are embedded synchronously (or near-synchronously) as they are created or updated. Used for user-generated content, wiki pages, support tickets.

```
┌─────────────────────────────────────────────────────────────────┐
│                     Batch Pipeline                              │
│  Source DB → Extract → Chunk → Embed (batch) → Upsert          │
│              Kafka / S3                                          │
└─────────────────────────────────────────────────────────────────┘

┌─────────────────────────────────────────────────────────────────┐
│                     Real-time Pipeline                          │
│  Write event → Kafka → Consumer → Embed (single) → Upsert      │
└─────────────────────────────────────────────────────────────────┘
```

## Batch Embedding

For N > 1M documents, single-threaded embedding is too slow. Strategies:

### Throughput Benchmarks (all-MiniLM-L6-v2, batch=256)

| Hardware | Throughput |
|----------|-----------|
| MacBook M2 (CPU) | ~1,500 docs/s |
| A10G GPU | ~12,000 docs/s |
| 4× A10G (data parallel) | ~45,000 docs/s |

### Optimal Batch Sizing

```python
from sentence_transformers import SentenceTransformer
import numpy as np

model = SentenceTransformer("intfloat/e5-small-v2", device="cpu")

def embed_batch(texts: list[str], batch_size: int = 256) -> np.ndarray:
    return model.encode(
        texts,
        batch_size=batch_size,
        normalize_embeddings=True,
        show_progress_bar=True,
        convert_to_numpy=True,
    )
```

Batch size 256 is usually optimal on CPU (fits in L3 cache). On GPU: 512–2048 depending on VRAM. If you see OOM: halve the batch size.

### Parallelising with ProcessPoolExecutor

```python
from concurrent.futures import ProcessPoolExecutor
import numpy as np

def embed_shard(texts: list[str]) -> np.ndarray:
    from sentence_transformers import SentenceTransformer
    model = SentenceTransformer("intfloat/e5-small-v2", device="cpu")
    return model.encode(texts, batch_size=256, normalize_embeddings=True)

n_workers = 4
corpus_shards = np.array_split(corpus, n_workers)
with ProcessPoolExecutor(max_workers=n_workers) as pool:
    results = list(pool.map(embed_shard, [s.tolist() for s in corpus_shards]))
embeddings = np.vstack(results)
```

**Gotcha**: SentenceTransformer models are not fork-safe if loaded before forking. Always load the model inside the worker function, not at module level.

## Embedding Cache

Caching prevents redundant embedding calls for identical inputs. This is critical when:
- Many documents contain repeated boilerplate (headers, footers).
- Real-time queries include repeated entities (product IDs, common questions).
- You serve multiple tenants with overlapping content.

### In-Process LRU Cache

```python
from functools import lru_cache
import hashlib, numpy as np

@lru_cache(maxsize=10_000)
def embed_cached(text: str) -> tuple:
    vec = model.encode([text], normalize_embeddings=True)[0]
    return tuple(vec)   # tuples are hashable; convert back to ndarray when needed
```

Limitation: cache does not persist across process restarts. Cold start = no cache benefit.

### Redis-Backed Distributed Cache

```python
import redis, hashlib, struct, numpy as np

r = redis.Redis(host="localhost", port=6379, db=0)
TTL = 3600 * 24     # 24 h

def _cache_key(text: str) -> str:
    return "emb:" + hashlib.sha256(text.encode()).hexdigest()

def embed_with_cache(text: str, dim: int = 384) -> np.ndarray:
    key = _cache_key(text)
    cached = r.get(key)
    if cached is not None:
        return np.frombuffer(cached, dtype=np.float32)
    vec = model.encode([text], normalize_embeddings=True)[0].astype(np.float32)
    r.setex(key, TTL, vec.tobytes())
    return vec
```

Storage per embedding: `dim × 4` bytes. At d=384: 1.5 KB/entry. 1M cached entries = 1.5 GB Redis memory. Use `maxmemory-policy allkeys-lru` to evict least-recently-used entries automatically.

### Cache Hit Rate and Staleness

**Hit rate** = cache_hits / (cache_hits + cache_misses). Target > 60% for cost savings to justify Redis overhead.

**Staleness** arises when the source document changes but the cached embedding remains. Solutions:
1. Versioned cache keys: `emb:v2:{hash}` — bump v on model upgrade to auto-invalidate.
2. TTL: short TTL for content that changes frequently; long TTL for static reference data.
3. Event-driven invalidation: on document update, delete the cache entry immediately.

```python
def invalidate(text: str):
    r.delete(_cache_key(text))
```

## Dimensionality Reduction

For cost/latency reduction after embedding, reduce d before indexing:

**PCA (Principal Component Analysis)**: linear, lossless up to N-1 components. Fast to fit but doesn't preserve non-linear structure.

**Matryoshka Representation Learning (MRL)**: built into the model — truncate to 256 or 512d with minimal recall drop. Preferred when the model supports it.

**UMAP / t-SNE**: non-linear, for visualisation only. Never use for production ANN indexing.

```python
from sklearn.decomposition import PCA
import numpy as np

# fit PCA on training corpus
pca = PCA(n_components=256, whiten=True)
pca.fit(train_embeddings)

# reduce at index time and query time
reduced_embs  = pca.transform(corpus_embeddings)
reduced_query = pca.transform(query_embedding.reshape(1, -1))
```

**Rule**: always reduce both corpus and query with the same fitted PCA. Never fit PCA on the query alone.

Variance explained: `sum(pca.explained_variance_ratio_[:256])` should be > 0.95 for the reduction to be lossless in practice.

## Monitoring Embedding Quality

### Embedding Drift

If you deploy a new embedding model version without re-indexing, old embeddings are incompatible with new query embeddings. The symptoms:
- Sudden drop in retrieval hit rate.
- Cosine similarity scores shift to lower values.
- User-reported "search is broken" at a specific date.

Mitigate: version your collections (`documents_v1`, `documents_v2`). Dual-write during migration. Switch traffic atomically when re-indexing is complete.

### Cluster Quality Metrics

```python
from sklearn.metrics import silhouette_score
from sklearn.cluster import KMeans

# sample 10k embeddings for efficiency
sample = embeddings[np.random.choice(len(embeddings), 10_000, replace=False)]
km = KMeans(n_clusters=50, n_init=5)
labels = km.fit_predict(sample)
silhouette = silhouette_score(sample, labels, sample_size=5000)
print(f"Silhouette: {silhouette:.3f}")   # > 0.1 means meaningful clusters exist
```

A drop in silhouette score over time can indicate that the content distribution has drifted away from the embedding space (domain shift).

### Retrieval Latency Monitoring

Instrument every embedding call and every ANN query:

```python
import time

def timed_embed(text: str) -> tuple[np.ndarray, float]:
    start = time.perf_counter()
    vec = embed_with_cache(text)
    return vec, time.perf_counter() - start

def timed_search(vec: np.ndarray, k: int = 10) -> tuple[list, float]:
    start = time.perf_counter()
    results = client.search("documents", vec, limit=k)
    return results, time.perf_counter() - start
```

Emit these latencies to Prometheus or Grafana Cloud LGTM:

```python
from prometheus_client import Histogram

EMBED_LAT = Histogram("embedding_latency_seconds", "Time to embed one input",
                       buckets=[0.001, 0.005, 0.01, 0.05, 0.1, 0.5, 1.0])
SEARCH_LAT = Histogram("vector_search_latency_seconds", "ANN search latency",
                        buckets=[0.001, 0.005, 0.01, 0.05, 0.1])
```

Alerts:
- `embedding_latency_seconds_p99 > 0.5s` — model server overloaded.
- `vector_search_latency_seconds_p99 > 0.05s` — index too large for RAM, paging to disk.
- `embedding_cache_hit_rate < 0.5` — cache ineffective; consider tuning TTL or max size.

## Real-Time Embedding Pipeline Pattern

```
Document write event (Kafka topic: documents.created)
    │
    ▼
Consumer group: embedding-workers (3 replicas)
    │
    ├── Fetch document from source DB
    ├── Chunk (sentence-level, overlap 1)
    ├── Embed (cached)
    ├── Upsert to Qdrant
    └── Commit Kafka offset
```

Using Kafka for the embedding pipeline provides back-pressure and replay. If the embedding model is slow, workers lag but never lose messages. Scale workers horizontally to increase throughput.

```python
from kafka import KafkaConsumer
import json

consumer = KafkaConsumer(
    "documents.created",
    bootstrap_servers=["kafka:9092"],
    group_id="embedding-workers",
    value_deserializer=lambda b: json.loads(b.decode()),
    max_poll_records=10,         # process 10 at a time for batching
    auto_offset_reset="earliest",
    enable_auto_commit=False,    # manual commit after successful upsert
)

for message in consumer:
    doc = message.value
    chunks = sentence_chunks(doc["content"])
    embeddings = embed_batch(["passage: " + c for c in chunks])
    upsert_to_qdrant(doc["id"], chunks, embeddings, doc["metadata"])
    consumer.commit()
```

## Production Checklist

1. Pin embedding model version in requirements.txt and container image.
2. Set a document token limit enforced by a tokenizer before embedding.
3. Deploy the embedding model as a separate service (gRPC, triton, text-embeddings-inference) so you can scale it independently.
4. Use Redis with LRU eviction and TTL for all embedding caches.
5. Monitor cache hit rate, embedding latency p99, and ANN latency p99.
6. Version your vector collections; never mix embeddings from different model versions.
7. Test embedding quality with NDCG@10 on a golden dataset after every model upgrade.
8. For multi-tenant systems: partition vectors by tenant (separate collections or Qdrant multi-tenancy) to prevent cross-tenant recall bleed.


## Debugging Production Embedding Pipelines

Production pipeline failures are often intermittent—a flaky embedding service, a cache eviction race, or a topic lag spike—and require distributed tracing and queue depth metrics to isolate.

| Symptom | Likely cause | Fix |
|---------|--------------|-----|
| Kafka consumer lag growing indefinitely | Embedding model throughput < message rate | Scale embedding service horizontally; increase batch size |
| Duplicate vectors in collection after retry | Idempotency not enforced; upsert uses `create` instead of `upsert` | Use `upsert_points` (Qdrant) or `upsert` (pgvector `ON CONFLICT DO UPDATE`) |
| Embedding latency p99 spikes every 30 minutes | Model warmup after container health restart | Set `minReplicas >= 1`; disable scale-to-zero for embedding service |
| Cache hit rate < 10% despite high duplicate traffic | Cache key includes timestamp or request ID | Strip volatile fields from cache key; key on content hash only |
| `text-embeddings-inference` OOM | Batch token count exceeds GPU memory | Set `--max-batch-tokens 16384` per GPU VRAM; use 24-token overlap chunker |
| Mixed model versions in one collection | Deployment deployed new model image without re-embedding | Pin model image tag in Deployment; version collections by model hash |
| Batch embedding returns fewer vectors than input | Model silently dropped overlong inputs | Enforce token limit pre-embedding with tokenizer; log drop events |
| Re-index job takes 10× longer than initial index | Sequential writes; no bulk upsert | Use Qdrant batch upsert (1000 points/request); disable optimizer during load |

### Diagnose each

```bash
# Check Kafka consumer lag
kafka-consumer-groups.sh --bootstrap-server kafka:9092   --group embedding-pipeline --describe | grep -v TOPIC | awk '{print $5}'

# Measure embedding service throughput
kubectl top pod -n embeddings --sort-by=cpu

# Check cache hit rate from Redis
redis-cli -h redis INFO stats | grep keyspace_hits
redis-cli -h redis INFO stats | grep keyspace_misses

# Inspect text-embeddings-inference metrics
curl http://tei-service:3000/metrics | grep -E 'batch_size|inference_duration|queue_size'

# Verify all vectors in a collection use the same model version
curl http://localhost:6333/collections/my_collection |   jq '.result.config.params.vectors.size'
```

### Diagnose duplicate and version issues

```bash
# Count total points in Qdrant
curl http://localhost:6333/collections/my_collection | jq '.result.points_count'

# Scroll through points and check model_version payload field
curl -X POST http://localhost:6333/collections/my_collection/points/scroll   -H 'Content-Type: application/json'   -d '{"limit": 5, "with_payload": ["model_version"], "with_vector": false}' | jq .
```

## Checkpoint

You're ready for the next module when you can, without looking anything up:

1. Why is `upsert` semantics (insert-or-replace) critical in an embedding pipeline, and what goes wrong without it?
2. A Kafka consumer group shows lag of 50,000 messages. What two metrics tell you whether to scale the embedding service or the vector DB writer?
3. What is the minimum information a cache key must contain to correctly deduplicate embedding requests?
4. Why should you pin the embedding model image tag to an exact digest rather than a mutable tag like `latest`?
5. `text-embeddings-inference` accepts a `--max-batch-tokens` flag. How does this differ from `--max-batch-size`?
6. You re-index with a new model but do not delete old vectors. What is the effect on retrieval quality, and how do you detect it?
7. Explain the role of a dead-letter queue in an embedding pipeline and what triggers a message to land there.
8. How do you benchmark end-to-end pipeline throughput (documents/second) in isolation from the LLM serving layer?
9. A batch embedding call returns 99 vectors for 100 input texts. What is the likely cause and how do you make the pipeline robust to it?

➡ Next: Challenge 01 — HNSW Parameter Tuning (`challenges/01-hnsw-parameter-tuning/`)