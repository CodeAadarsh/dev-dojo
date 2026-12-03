# Vector Databases & Semantic Search — Learning Path & Syllabus

> **Difficulty:** Advanced  
> **Estimated time:** 20–28 h  
> **Prerequisites:** Python 3.10+, Basic SQL, Docker / kind, Familiarity with LLMs and embeddings  
> **Topics:** ai, vector-db, embeddings, rag, semantic-search

---

## About This Course

Go deep on the machinery that powers retrieval-augmented generation and semantic search: from the mathematics of embedding spaces and ANN index algorithms (HNSW, IVF-PQ, LSH) through hands-on operation of pgvector, Qdrant, and Weaviate, to production concerns — hybrid BM25+dense retrieval with RRF fusion, chunking strategies that maximise retrieval quality, embedding cache design, multi-tenancy, StatefulSet deployments on Kubernetes, and snapshot-based backup/restore. Eight progressive challenges take you from tuning HNSW recall parameters in pure Python to operating live vector databases inside kind clusters.

---

## Modules

This course has **8 guided reading modules**. Work through them in order — each ends with a Checkpoint section to test your understanding before moving on.

### Module 01: Module 1 — Embedding Fundamentals


### Module 02: Module 2 — ANN Algorithms


### Module 03: Module 3 — pgvector Deep Dive


### Module 04: Module 4 — Qdrant & Weaviate


### Module 05: Module 5 — RAG Architecture


### Module 06: Module 6 — Hybrid Search


### Module 07: Module 7 — Vector DBs on Kubernetes


### Module 08: Module 8 — Production Embedding Pipelines


---

## Challenges

This course has **8 hands-on challenges**. Each challenge plants a scenario in your terminal; you investigate and capture the flag.

| # | Challenge | Difficulty | Type | Est. | Points |
|---|-----------|-----------|------|------|--------|
| 1 | HNSW Parameter Tuning for 95% Recall | Hard | verifier | 45 min | 60 pts |
| 2 | pgvector IVFFlat Index on Embeddings Column | Hard | verifier | 40 min | 60 pts |
| 3 | Qdrant Payload-Filtered Search | Medium | verifier | 30 min | 40 pts |
| 4 | Hybrid Search with Reciprocal Rank Fusion | Hard | verifier | 50 min | 60 pts |
| 5 | Semantic Chunking for RAG | Hard | verifier | 45 min | 60 pts |
| 6 | Embedding LRU Cache with 60% Hit Rate | Insane | verifier | 60 min | 100 pts |
| 7 | Weaviate Multi-Tenancy Setup | Hard | verifier | 45 min | 60 pts |
| 8 | Qdrant Snapshot Restore | Insane | verifier | 60 min | 100 pts |

### Challenge Objectives

**1. HNSW Parameter Tuning for 95% Recall:** A synthetic dataset of 10,000 1536-dimensional vectors has been seeded in your work directory. The default HNSW index (ef_construction=64, M=8) achieves only ~87% recall@10. Tune ef_construction and M so that recall@10 on the provided 100-query test set reaches at least 0.95. Write your parameters into params.json. The verifier runs the recall test and checks the result.
**2. pgvector IVFFlat Index on Embeddings Column:** A PostgreSQL 16 pod with pgvector is running in the dojo-pgvector namespace. The vectordb database has a 'documents' table with an 'embedding vector(384)' column loaded with 5000 rows, but no index — queries are full scans. Create an IVFFlat index (cosine ops) with an appropriate lists count, then verify the index exists via the verifier.
**3. Qdrant Payload-Filtered Search:** Qdrant is running in the dojo-qdrant namespace with a 'corpus' collection seeded with 1000 vectors, each tagged with a 'category' payload field. Write a Python script that performs a filtered search returning only vectors where category='production', with a result count between 5 and 20. kubectl cp the script into the qdrant pod and run it. The script writes its result count to a ConfigMap. The verifier checks the ConfigMap.
**4. Hybrid Search with Reciprocal Rank Fusion:** A corpus of 500 technical passages, a BM25 index, a dense HNSW index, and a golden evaluation set (20 queries with graded relevance) are pre-built in your work directory. Implement Reciprocal Rank Fusion to merge BM25 and dense ranked lists. The verifier runs your implementation and checks NDCG@10 >= 0.80.
**5. Semantic Chunking for RAG:** A synthetic 50-section technical document is in your work directory. Implement semantic chunking (split on sentence boundaries where consecutive sentence similarity drops below 0.70, with 1-sentence overlap). The verifier checks: chunk count is between 20 and 120, and average chunk length is between 80 and 600 characters.
**6. Embedding LRU Cache with 60% Hit Rate:** A test workload simulates 1000 embedding requests where ~65% are repeated inputs. Implement an LRU cache backed by a dict (no Redis required) with configurable maxsize and TTL. The cache must achieve a hit rate >= 60% on the test workload. The verifier runs the test harness and checks the reported hit rate.
**7. Weaviate Multi-Tenancy Setup:** Weaviate 1.25.0 is deployed in dojo-weaviate. Create a class 'Article' with multi-tenancy enabled, then add exactly 3 tenants: tenant-alpha, tenant-beta, tenant-gamma. The verifier uses kubectl exec curl to list tenants and checks all 3 are present.
**8. Qdrant Snapshot Restore:** Qdrant is running in dojo-qdrant-restore with a pre-seeded collection 'source' containing 500 vectors. Create a snapshot of the 'source' collection, then restore it into a new collection called 'restored'. The verifier calls the Qdrant count API via kubectl exec and checks that 'restored' has exactly 500 vectors.

---

## Suggested Learning Order

```
Module 1: Module 1 — Embedding Fundamentals
  ↓
Module 2: Module 2 — ANN Algorithms
  ↓
Module 3: Module 3 — pgvector Deep Dive
  ↓
Module 4: Module 4 — Qdrant & Weaviate
  ↓
Module 5: Module 5 — RAG Architecture
  ↓
Module 6: Module 6 — Hybrid Search
  ↓
Module 7: Module 7 — Vector DBs on Kubernetes
  ↓
Module 8: Module 8 — Production Embedding Pipelines
  ↓
Challenge 1: HNSW Parameter Tuning for 95% Recall
  ↓
Challenge 2: pgvector IVFFlat Index on Embeddings Column
  ↓
Challenge 3: Qdrant Payload-Filtered Search
  ↓
Challenge 4: Hybrid Search with Reciprocal Rank Fusion
  ↓
Challenge 5: Semantic Chunking for RAG
  ↓
Challenge 6: Embedding LRU Cache with 60% Hit Rate
  ↓
Challenge 7: Weaviate Multi-Tenancy Setup
  ↓
Challenge 8: Qdrant Snapshot Restore
```

> **Track your progress** using the platform — solved challenges show a checkmark on the course page, and each module page shows "Module X of Y" so you always know where you are.
