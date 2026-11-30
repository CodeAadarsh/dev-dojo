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
