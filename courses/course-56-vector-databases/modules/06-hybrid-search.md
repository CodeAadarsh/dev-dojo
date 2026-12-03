# Module 6 — Hybrid Search

## Why Hybrid?

Dense embeddings encode semantics but fail on lexical precision: a query for "GPT-4o API rate limit" retrieves documents about language models in general, missing the exact phrase. BM25 handles exact token matching perfectly but is blind to synonymy.

Combining both: dense covers semantic relevance, sparse covers lexical precision. On BEIR benchmark, hybrid typically outperforms either alone by 3–8 NDCG points across diverse corpora.

## BM25 (Sparse Retrieval)

BM25 (Best Match 25) is a probabilistic term-weighting model:

```
score(q, d) = Σ_t∈q  IDF(t) × (tf(t,d) × (k1+1)) / (tf(t,d) + k1×(1 - b + b×|d|/avgdl))
```

Where:
- `IDF(t) = log((N - df(t) + 0.5) / (df(t) + 0.5) + 1)` — inverse document frequency
- `tf(t,d)` — term frequency in document d
- `|d|` — document length, `avgdl` — average document length
- `k1` (default 1.5) — term saturation; `b` (default 0.75) — length normalisation

BM25 produces a **sparse vector**: a dict of {term_id: score}. Only non-zero terms are stored. Dot product between query sparse vector and doc sparse vector is the retrieval score.

```python
from rank_bm25 import BM25Okapi

corpus = [doc.split() for doc in documents]
bm25 = BM25Okapi(corpus)

query_tokens = query.split()
bm25_scores = bm25.get_scores(query_tokens)   # shape: (N,)
# argsort descending to get ranked list
bm25_ranked = bm25_scores.argsort()[::-1]
```

## Learned Sparse Retrieval (SPLADE)

SPLADE (SParse Lexical AnD Expansion model) trains a transformer to produce sparse vectors where the activations are token weights learned end-to-end. Unlike BM25, SPLADE expands terms: query "car" activates "vehicle", "automobile", "automotive" in the sparse vector.

BGE-M3 combines SPLADE-style sparse vectors with dense vectors in one model. This is the state of the art for hybrid retrieval from a single encoder.

## Reciprocal Rank Fusion (RRF)

RRF (Cormack et al., 2009) merges ranked lists without needing score normalisation:

```
RRF_score(d) = Σ_r 1 / (k + rank_r(d))
```

Where `k` (default 60) is a stabilising constant, `rank_r(d)` is the rank of document d in result list r (1-indexed), and the sum is over all result lists being fused.

The intuition: a document ranked #1 in every list gets the highest RRF score. A document ranked #100 in one list but #2 in another still gets a reasonable score. The constant k prevents top-ranked documents from dominating.

```python
def rrf_fusion(ranked_lists: list[list[int]], k: int = 60) -> list[tuple[int, float]]:
    scores: dict[int, float] = {}
    for ranked in ranked_lists:
        for rank, doc_id in enumerate(ranked, start=1):
            scores[doc_id] = scores.get(doc_id, 0.0) + 1.0 / (k + rank)
    return sorted(scores.items(), key=lambda x: x[1], reverse=True)
```

RRF's strength: it is robust to score scale differences between BM25 (bounded ~0–20) and cosine similarity (bounded ~-1 to 1). No calibration needed.

### Weighted RRF

```python
def weighted_rrf(ranked_lists: list[list[int]], weights: list[float], k: int = 60):
    scores: dict[int, float] = {}
    for w, ranked in zip(weights, ranked_lists):
        for rank, doc_id in enumerate(ranked, start=1):
            scores[doc_id] = scores.get(doc_id, 0.0) + w / (k + rank)
    return sorted(scores.items(), key=lambda x: x[1], reverse=True)

# 70% dense, 30% sparse
merged = weighted_rrf([dense_ranked, sparse_ranked], weights=[0.7, 0.3])
```

## Linear Score Fusion (Alternative to RRF)

Normalise scores from each retriever to [0, 1] then combine:

```python
def min_max_norm(scores: list[float]) -> list[float]:
    lo, hi = min(scores), max(scores)
    return [(s - lo) / (hi - lo + 1e-9) for s in scores]

alpha = 0.5  # weight for dense; 1-alpha for sparse
fused = [alpha * d + (1-alpha) * s
         for d, s in zip(min_max_norm(dense_scores), min_max_norm(sparse_scores))]
```

Weakness: requires calibrating alpha per domain. RRF is more robust in practice.

## Cross-Encoder Re-Ranking

A bi-encoder (dual encoder) retrieves candidates fast but independently encodes query and document. A **cross-encoder** (a.k.a. reranker) jointly encodes the query-document pair, allowing full attention cross-interaction — far more accurate but O(k) inference calls:

```
Stage 1: bi-encoder retrieves top-100 candidates from vector index  (~5 ms)
Stage 2: cross-encoder scores each of the 100 pairs         (~150 ms on CPU)
Stage 3: return top-5 by cross-encoder score                (~0 ms)
```

```python
from sentence_transformers import CrossEncoder

reranker = CrossEncoder("cross-encoder/ms-marco-MiniLM-L-6-v2")

# passages: list of 100 candidate strings
pairs = [(query, passage) for passage in passages]
scores = reranker.predict(pairs)   # shape: (100,)
top5 = sorted(zip(scores, passages), reverse=True)[:5]
```

Popular cross-encoder models:
- `cross-encoder/ms-marco-MiniLM-L-6-v2`: fast (MiniLM), trained on MS-MARCO passage ranking.
- `BAAI/bge-reranker-large`: strong multilingual reranker.
- `mixedbread-ai/mxbai-rerank-large-v1`: SOTA on BEIR as of 2024.

## ColBERT — Late Interaction

ColBERT (Khattab & Zaharia, 2020) is a middle ground between bi-encoder (fast, less accurate) and cross-encoder (slow, more accurate).

Each token in the query and each token in the document gets its own embedding. The score is the sum of maximum similarities between query tokens and document tokens:

```
score(q, d) = Σ_i∈q  max_{j∈d}  (Eqᵢ · Edⱼ)
```

This "late interaction" allows the model to attend over all document tokens without the O(N×d) retrieval cost of a cross-encoder. ColBERT indexes a matrix per document (not a single vector), stored in RAGatouille or Vespa.

## End-to-End Hybrid Pipeline

```python
from rank_bm25 import BM25Okapi
import hnswlib, numpy as np
from sentence_transformers import SentenceTransformer, CrossEncoder

# --- Indexing ---
model       = SentenceTransformer("intfloat/e5-small-v2")
reranker    = CrossEncoder("cross-encoder/ms-marco-MiniLM-L-6-v2")
bm25        = BM25Okapi([d.split() for d in corpus])
dense_index = hnswlib.Index(space="cosine", dim=384)
dense_index.init_index(max_elements=len(corpus), ef_construction=128, M=16)
dense_index.add_items(model.encode(["passage: " + d for d in corpus]))
dense_index.set_ef(100)

# --- Retrieval ---
def hybrid_search(query: str, k: int = 10, top_n: int = 5) -> list[str]:
    # sparse
    bm25_scores = bm25.get_scores(query.split())
    sparse_ranked = bm25_scores.argsort()[::-1][:k].tolist()

    # dense
    q_emb = model.encode(["query: " + query], normalize_embeddings=True)
    dense_ranked, _ = dense_index.knn_query(q_emb, k=k)
    dense_ranked = dense_ranked[0].tolist()

    # RRF
    merged = rrf_fusion([dense_ranked, sparse_ranked])
    top_k_ids = [doc_id for doc_id, _ in merged[:k]]

    # re-rank
    pairs  = [(query, corpus[i]) for i in top_k_ids]
    scores = reranker.predict(pairs)
    ranked = sorted(zip(scores, top_k_ids), reverse=True)
    return [corpus[i] for _, i in ranked[:top_n]]
```

## Hybrid Search in Qdrant (Sparse + Dense)

```python
from qdrant_client.models import SparseVector, NamedSparseVector, Prefetch, Query, FusionQuery, Fusion

results = client.query_points(
    collection_name="documents",
    prefetch=[
        Prefetch(query=NamedSparseVector(name="text", vector=SparseVector(
            indices=sparse_indices, values=sparse_values
        )), using="text", limit=100),
        Prefetch(query=query_dense_emb, using="dense", limit=100),
    ],
    query=FusionQuery(fusion=Fusion.RRF),
    limit=10,
)
```

## Tuning Hybrid Search

1. Start with equal weights (alpha=0.5 or equal RRF weights).
2. Evaluate NDCG@10 on a golden dataset with both sparse-only, dense-only, and hybrid.
3. If your domain is terminology-heavy (medical, legal, code): increase sparse weight.
4. If your domain is conversational / paraphrase-rich: increase dense weight.
5. Add a cross-encoder re-ranker and measure MRR@5 improvement — usually +5–15 points on hard queries.
6. Monitor latency: stage-1 retrieval + stage-2 reranking. The reranker is the bottleneck on CPU.


## Debugging Hybrid Search

Hybrid search adds a sparse index and a fusion layer on top of dense search—each layer introduces its own failure modes that can silently degrade retrieval quality.

| Symptom | Likely cause | Fix |
|---------|--------------|-----|
| Hybrid scores lower than dense-only on NDCG@10 | Sparse and dense scores on incompatible scales; linear interpolation breaks | Switch from linear combination to RRF (rank-reciprocal fusion) |
| BM25 scores very high for rare terms that are not relevant | IDF weighting not calibrated to corpus | Rebuild BM25 index after corpus stabilises; consider BM25+ variant |
| Sparse vector index not built in Qdrant | SPLADE model output not being stored as sparse vectors | Confirm collection has `sparse_vectors` config; pass `SparseVector` on upsert |
| Cross-encoder re-ranker dramatically increases latency | Running re-ranker on GPU with large batch | Limit stage-1 to top-50; re-rank top-50 to top-5; cache re-rank on repeated queries |
| Hybrid search slower than dense-only by 3× | Sparse and dense retrieval running serially | Use Qdrant's prefetch API or parallel async calls |
| RRF fusion gives equal weight to both channels | That is by design; tune `k` parameter in RRF | Increase `k` to reduce weight of top-ranked dense results when sparse should dominate |
| Re-ranker cross-encoder returns poor results | Model not trained on your domain | Fine-tune a cross-encoder on your domain QA pairs |
| `alpha` parameter has no visible effect on results | Linear interpolation requires score normalisation first | Min-max normalise both score distributions before interpolating |

### Diagnose each

```bash
# Compare sparse-only, dense-only, hybrid with NDCG@10
python3 -I -c "
import numpy as np
from sklearn.metrics import ndcg_score

def evaluate_pipeline(retriever, queries, golden):
    scores = []
    for q, relevant_ids in zip(queries, golden):
        results = retriever.search(q, k=10)
        y_true = [1 if r.id in relevant_ids else 0 for r in results]
        y_score = list(range(10, 0, -1))  # rank-based
        scores.append(ndcg_score([y_true], [y_score]))
    return np.mean(scores)

# Run for each retriever variant and compare
print('Sparse NDCG@10:', evaluate_pipeline(sparse_retriever, queries, golden))
print('Dense NDCG@10:', evaluate_pipeline(dense_retriever, queries, golden))
print('Hybrid NDCG@10:', evaluate_pipeline(hybrid_retriever, queries, golden))
"

# Inspect Qdrant sparse vector storage
curl -X POST http://localhost:6333/collections/my_coll/points   -H 'Content-Type: application/json'   -d '{"ids": [1], "with_vector": ["sparse_text"]}' | jq .
```

## Checkpoint

You're ready for the next module when you can, without looking anything up:

1. What is RRF (Reciprocal Rank Fusion) and why is it preferred over linear score interpolation for hybrid search?
2. BM25 returns high scores for rare tokens. What component of BM25 produces this behaviour, and is it always desirable?
3. In Qdrant's prefetch API, what is the role of the `using` parameter, and how does it specify which vector index to query?
4. SPLADE produces sparse vectors. What distinguishes them from BM25 sparse vectors in terms of vocabulary coverage?
5. A cross-encoder re-ranker improves MRR@5 by 12 points but adds 800ms latency. What architectural changes bring this under 200ms?
6. When is a dense-only retriever better than a hybrid retriever, and when is a hybrid retriever better?
7. What does NDCG@10 measure and why is it preferred over recall@10 for ranking evaluation?
8. Explain the alpha parameter in linear hybrid fusion and its valid range.
9. After tuning, your sparse-only NDCG@10 is 0.72, dense-only is 0.78, and hybrid is 0.75. What does this suggest about your hybrid implementation?

➡ Next: Module 7 — Vector DBs on Kubernetes (`07-vector-dbs-on-k8s.md`)