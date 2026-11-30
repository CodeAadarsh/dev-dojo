# Challenge 1 — HNSW Parameter Tuning for 95% Recall

## Situation

You have been handed an HNSW index built with conservative defaults. It runs fast but only achieves 87% recall@10 on a known query set — meaning 1 in 8 true nearest neighbours is missed.

Your task: raise recall@10 to 0.95 or above by tuning the two key HNSW build parameters and saving them into `params.json`. The verifier rebuilds the index with your parameters and measures recall on a held-out query set.

## Setup

Run setup.sh first. It creates the work directory and all required files:

```
~/.kube-dojo-work/vector-databases/01-hnsw-parameter-tuning/
├── corpus.npy        # 10,000 × 1536 float32 vectors (L2-normalised)
├── queries.npy       # 100 × 1536 float32 query vectors
├── ground_truth.npy  # 100 × 10 int32 — exact KNN neighbour IDs per query
├── test_recall.py    # test harness — do not modify
└── params.json       # YOUR TASK: edit this file
```

## Task

Edit `~/.kube-dojo-work/vector-databases/01-hnsw-parameter-tuning/params.json`:

```json
{
  "ef_construction": 64,
  "M": 8,
  "ef_search": 50
}
```

Tune `ef_construction`, `M`, and `ef_search` so that the test harness reports `recall >= 0.95`.

## Parameters Reference

| Parameter | Role | Default | Range to explore |
|-----------|------|---------|-----------------|
| `ef_construction` | Beam width during index build (more = better graph quality) | 64 | 100–512 |
| `M` | Max edges per node per layer | 8 | 12–64 |
| `ef_search` | Beam width at query time | 50 | 50–400 |

**ef_search must be >= k (10).**

## Verification

```bash
~/.kube-dojo-work/vector-databases/01-hnsw-parameter-tuning/test_recall.py
```

The test script prints recall@10. When it shows `>= 0.95`, run the verifier:

```bash
bash <(cat challenges/01-hnsw-parameter-tuning/verify.sh)
```

## Hints

- ef_construction=200, M=16 is a commonly recommended starting point.
- Recall scales roughly as: doubling ef_construction adds +3–5 recall points.
- ef_search is cheaper to tune than rebuilding the index — iterate on it first.
- The index must be rebuilt whenever you change ef_construction or M.
