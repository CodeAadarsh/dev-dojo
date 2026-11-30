# Solution — Hybrid Search with RRF

## Implementation

```python
def rrf_fusion(dense_ranked: list, sparse_ranked: list, k: int = 60) -> list:
    scores: dict = {}
    for ranked_list in [dense_ranked, sparse_ranked]:
        for position, doc_id in enumerate(ranked_list):
            scores[doc_id] = scores.get(doc_id, 0.0) + 1.0 / (k + position + 1)
    return sorted(scores, key=lambda d: scores[d], reverse=True)
```

That is the complete implementation — 4 lines. The key insight is that the rank is 1-based (position + 1) and `k=60` prevents the top result from dominating by limiting the maximum contribution to `1/(60+1) ≈ 0.016`.

## Why RRF Works Here

The corpus has 5 topic clusters. Dense search is very good at topic matching (the embeddings are structured by topic). BM25 is good at keyword overlap. For queries where the dense embedding is imprecise but the BM25 keywords match well (or vice versa), RRF ensures the document appears in the final list via the other retriever.

A document ranked #1 in dense and #3 in BM25 gets: 1/(60+1) + 1/(60+3) ≈ 0.0320.
A document ranked #1 in dense only (not in BM25 top-50) gets: 1/(60+1) ≈ 0.0164.
RRF rewards cross-retriever agreement.

## Why NDCG@10 Exceeds 0.80

The dataset is designed so that the same-topic documents are relevant (grade 1–3). Both retrievers find them, just in slightly different orders. After RRF fusion, the top-10 results are dominated by same-topic documents, boosting NDCG significantly above either retriever alone.
