# Solution — HNSW Parameter Tuning

## Root Cause

The default parameters (ef_construction=64, M=8) produce a sparse graph where many neighbourhood links are suboptimal. The beam search at index-build time only considers 64 candidates, so edges that should exist are not created. At query time, with ef_search=50 the beam is too narrow to recover from the poor graph structure.

## Working Solution

```json
{
  "ef_construction": 200,
  "M": 16,
  "ef_search": 150
}
```

This achieves recall@10 of approximately 0.96–0.97 on this dataset.

## Why These Values

**ef_construction=200**: during build, consider 200 candidates per node when selecting edges. The improvement from 64→200 is about +6 recall points. Going beyond 400 yields diminishing returns (< 1 point) for 3× longer build time.

**M=16**: each node stores 16 bidirectional edges per layer. Doubling from 8→16 improves graph connectivity significantly. The memory cost per node is 128 bytes extra (16 edges × 8 bytes). For 10k vectors this is negligible.

**ef_search=150**: at query time, track 150 candidates. Must be ≥ k=10. The rule of thumb is ef_search ≈ 10×k for good recall. Going to 300 may add another +0.5 recall points at ~2× latency.

## Alternative Tuning Strategy

Sweep ef_construction with fixed M=16:

```python
import hnswlib, numpy as np, json, os

work = os.path.expanduser("~/.kube-dojo-work/vector-databases/01-hnsw-parameter-tuning")
corpus       = np.load(f"{work}/corpus.npy")
queries      = np.load(f"{work}/queries.npy")
ground_truth = np.load(f"{work}/ground_truth.npy")
k = 10

for ef_c in [100, 150, 200, 300, 400]:
    idx = hnswlib.Index(space="ip", dim=corpus.shape[1])
    idx.init_index(max_elements=len(corpus), ef_construction=ef_c, M=16)
    idx.add_items(corpus)
    idx.set_ef(150)
    labels, _ = idx.knn_query(queries, k=k)
    hits = sum(len(set(ground_truth[i]) & set(labels[i])) for i in range(len(queries)))
    recall = hits / (len(queries) * k)
    print(f"ef_construction={ef_c:4d}  recall@{k}={recall:.4f}")
```

## Saving the Solution

```bash
cat > ~/.kube-dojo-work/vector-databases/01-hnsw-parameter-tuning/params.json << 'EOF'
{
  "ef_construction": 200,
  "M": 16,
  "ef_search": 150
}
EOF
python3 ~/.kube-dojo-work/vector-databases/01-hnsw-parameter-tuning/test_recall.py
```
