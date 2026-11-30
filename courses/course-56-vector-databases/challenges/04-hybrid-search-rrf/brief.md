# Challenge 4 — Hybrid Search with Reciprocal Rank Fusion

## Situation

Your work directory contains:
- A 500-document technical corpus
- Pre-computed dense embeddings (128d)
- A BM25 index scaffold
- 20 evaluation queries with graded relevance labels (0–3)
- A test harness measuring NDCG@10

The baseline dense-only search achieves NDCG@10 ≈ 0.70. The baseline BM25-only search achieves NDCG@10 ≈ 0.65. Your task: implement Reciprocal Rank Fusion to merge both ranked lists and push NDCG@10 to 0.80 or above.

## Work Directory

```
~/.kube-dojo-work/vector-databases/04-hybrid-search-rrf/
├── corpus.json          # 500 documents with id, content, tokens
├── embeddings.npy       # 500 × 128 float32 (L2-normalised)
├── queries.json         # 20 queries: id, text, tokens
├── query_embeddings.npy # 20 × 128 float32
├── qrels.json           # relevance labels: {query_id: {doc_id: grade}}
├── bm25_index.pkl       # pre-fitted BM25Okapi object
├── hnsw_index.bin       # pre-built hnswlib index
├── rrf_search.py        # YOUR TASK: implement rrf_fusion() here
└── test_ndcg.py         # test harness — do not modify
```

## Task

Edit `rrf_search.py`. It already imports everything and has function stubs. Implement:

```python
def rrf_fusion(dense_ranked: list[int], sparse_ranked: list[int], k: int = 60) -> list[int]:
    """
    Merge two ranked lists using Reciprocal Rank Fusion.
    Returns a merged list of doc IDs sorted by descending RRF score.
    dense_ranked and sparse_ranked are lists of doc IDs (0-indexed), best first.
    k: RRF stabilisation constant (default 60).
    """
    ...
```

Then run the test:

```bash
python3 ~/.kube-dojo-work/vector-databases/04-hybrid-search-rrf/test_ndcg.py
```

## RRF Formula

```
rrf_score(d) = Σ_r  1 / (k + rank_r(d))
```

Where `rank_r(d)` is the 1-based position of document d in ranked list r.

## Verification

```bash
bash challenges/04-hybrid-search-rrf/verify.sh
```
