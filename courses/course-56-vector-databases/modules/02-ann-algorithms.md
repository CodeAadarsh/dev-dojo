# Module 2 — ANN Algorithms

## Why Approximate Nearest Neighbour?

Exact KNN scans every vector in the index. At 1M vectors and d=1536:

```
1,000,000 × 1,536 × 4 bytes = 6 GB  read per query (worst case)
```

Brute-force on CPU: ~200–500 ms per query. Brute-force on GPU (FAISS flat): ~2 ms but requires the full index to fit in GPU VRAM.

ANN trades a bounded amount of recall for sub-linear latency. The acceptable tradeoff for most search products: recall@10 >= 0.95, latency p99 < 10 ms.

## Exact KNN

Build: O(1) — no index structure.  
Query: O(N × d) — full scan.  
Recall@k: 1.0 always.

Feasible for: N < 50 k (can fit in CPU cache), or on GPU with FAISS `IndexFlatL2` / `IndexFlatIP`.

```python
import faiss, numpy as np

d = 128
xb = np.random.randn(100_000, d).astype("float32")
xq = np.random.randn(10, d).astype("float32")

index = faiss.IndexFlatL2(d)
index.add(xb)
D, I = index.search(xq, k=10)
```

## HNSW — Hierarchical Navigable Small World

HNSW (Malkov & Yashunin, 2016) is the dominant algorithm for in-process ANN. It builds a multi-layer graph where:

- **Layer 0**: dense graph — every inserted node has up to `M` bidirectional edges to its nearest neighbours.
- **Layers 1..L**: sparse skip-list-like layers for navigation. Each node appears in higher layers with probability `(1/M)^L` (geometric distribution controlled by `mL = 1/ln(M)`; since exp(-1/mL) = exp(-ln(M)) = 1/M, the per-layer survival probability is 1/M — not 1/e).

### Build Phase

For each new element q:
1. Randomly assign a maximum layer `l` for this element.
2. Starting from the entry point at the top layer, greedily descend to layer `l+1` choosing the closest neighbour at each step.
3. At layer `l` down to 0: use a beam search with `ef_construction` candidates, pick the `M` nearest as neighbours, add bidirectional edges.

**ef_construction** (default 100–200): beam width during index build. Higher = better graph quality = higher recall, but slower build and more RAM.

**M** (default 16–32): max edges per node per layer. Higher M → denser graph → better recall at high load, but O(M × d) extra memory per node.

### Query Phase

Greedy beam search from the entry point:
1. Navigate from top layer down to layer 0 following the best edge.
2. At layer 0, expand with `ef_search` (a.k.a. `ef` at query time) candidates.
3. Return the top-k from ef_search candidates.

**ef_search** (default 50): query-time beam width. Must be >= k. Higher ef_search → higher recall, higher latency. This is the primary tuning knob at serving time.

### Complexity

Build: O(N × M × log(N))  
Query: O(log(N)) expected (empirically near-constant for N < 100M)

### HNSW Recall vs Latency Tradeoff

| ef_construction | M | ef_search | recall@10 | QPS (1M, 1536d) |
|-----------------|---|-----------|-----------|-----------------|
| 64 | 8 | 50 | 0.87 | 1,200 |
| 128 | 16 | 100 | 0.95 | 800 |
| 256 | 32 | 200 | 0.98 | 400 |
| 512 | 64 | 400 | 0.99 | 200 |

Memory: approximately `M × d × 4 bytes × N` for the graph + raw vectors.

### HNSW in hnswlib (Python)

```python
import hnswlib, numpy as np

dim = 128
n   = 100_000

index = hnswlib.Index(space="cosine", dim=dim)
index.init_index(max_elements=n, ef_construction=200, M=16)
index.add_items(np.random.randn(n, dim))
index.set_ef(100)                       # ef_search

labels, distances = index.knn_query(np.random.randn(10, dim), k=10)
```

## IVF-PQ — Inverted File Index with Product Quantisation

IVF-PQ (FAISS) is the go-to for billion-scale in-memory indexes.

### IVF (Inverted File)

Partition the vector space into `nlist` Voronoi cells using k-means. At query time, probe the `nprobe` closest cells instead of all N vectors.

Build: O(N × d × nlist) for training.  
Query: O(nprobe/nlist × N × d).

Recall degrades if the true nearest neighbour falls in an un-probed cell. Increasing nprobe recovers recall at the cost of latency.

### PQ (Product Quantisation)

Compress each d-dimensional vector into a short code of `M` subvectors × `nbits` bits:

```
d=128, M=8, nbits=8  →  8 bytes per vector  (vs 512 bytes at float32)
compression ratio: 64×
```

Each subvector is independently quantised to its nearest centroid from a learned codebook of 2^nbits entries. Distance is approximated from the compressed code using an Asymmetric Distance Computation (ADC) lookup table.

### FAISS IVF-PQ

```python
import faiss, numpy as np

d, n = 128, 1_000_000
M_pq, nbits = 8, 8

quantiser = faiss.IndexFlatL2(d)
index = faiss.IndexIVFPQ(quantiser, d, nlist=1024, M=M_pq, nbits=nbits)
index.train(np.random.randn(100_000, d).astype("float32"))
index.add(np.random.randn(n, d).astype("float32"))
index.nprobe = 32
D, I = index.search(np.random.randn(10, d).astype("float32"), k=10)
```

Memory: ~8 bytes × N = 8 MB for 1M vectors. Original flat index = 512 MB.

## ANNOY — Approximate Nearest Neighbours Oh Yeah

Spotify's ANNOY builds a forest of random projection trees:

- Split the dataset recursively at random hyperplanes until each leaf has ≤ k elements.
- Build `n_trees` such trees.
- At query time, search all trees in parallel, aggregate candidates, return top-k by exact distance.

Build: O(N × d × n_trees × log N).  
Query: O(n_trees × log N × d).

ANNOY cannot be updated after build (static index). It supports `search_k` to control the candidate pool size at query time. Competitive on disk-based workloads because it can mmap the index.

```python
from annoy import AnnoyIndex
import numpy as np

d, n = 128, 100_000
t = AnnoyIndex(d, "angular")
for i in range(n):
    t.add_item(i, np.random.randn(d))
t.build(n_trees=10)
t.save("index.ann")

u = AnnoyIndex(d, "angular")
u.load("index.ann")
neighbours, distances = u.get_nns_by_vector(np.random.randn(d), n=10, include_distances=True)
```

## LSH — Locality-Sensitive Hashing

LSH hashes similar items into the same bucket with high probability. For cosine similarity, random hyperplane LSH:

- Draw L × K random unit vectors.
- Hash each vector to an L-bit signature by sign(v · rᵢ) for each random vector rᵢ.
- Build hash tables (L tables, K bits each). Two vectors with high cosine similarity share the same hash bucket with probability proportional to their angle.

LSH has poor recall at high precision targets versus HNSW and IVF-PQ; it is mainly used in streaming/distributed scenarios (MinHash LSH for Jaccard, SimHash for near-duplicate detection).

## Algorithm Comparison

| Algorithm | Build | Query | Memory | Mutable | Disk-based | Best for |
|-----------|-------|-------|--------|---------|------------|----------|
| Exact KNN | O(1) | O(N) | O(N) | Yes | No | N < 50k |
| HNSW | O(N log N) | O(log N) | O(N×M) | Yes (insert) | No | General purpose, N < 100M |
| IVF-PQ | O(N) + train | O(nprobe/nlist × N) | O(N/64×) | Batch add | Yes (mmap) | Billion scale, constrained RAM |
| ANNOY | O(N log N) | O(n_trees × log N) | O(N×n_trees) | No | Yes (mmap) | Read-heavy, disk I/O |
| LSH | O(N) | O(L × K) | O(L × N) | Yes | Yes | Streaming, dedup |

## Recall@k Definition

```
recall@k = |true_k_neighbours ∩ retrieved_k_neighbours| / k
```

Measured by comparing ANN results to exact KNN results on a held-out query set. recall@10 >= 0.95 is the common production target. recall@1 is called accuracy in classification contexts.

## Choosing an Algorithm in Practice

1. N < 100 k: FAISS flat (exact) — no recall tradeoff needed.
2. N < 50 M, latency-sensitive: HNSW in Qdrant/pgvector/hnswlib.
3. N > 100 M, RAM-constrained: IVF-PQ in FAISS or Qdrant's on-disk index.
4. Static, disk-mapped, Spotify-style: ANNOY.
5. Streaming dedup: MinHash LSH via datasketch.


## Debugging ANN Index Performance

ANN index problems manifest as either unacceptably low recall or unacceptably high query latency—both require understanding the index's internal parameters.

| Symptom | Likely cause | Fix |
|---------|--------------|-----|
| recall@10 < 0.90 on HNSW index | `ef` search parameter too low | Increase `ef` (search beam width); typical range 64–512 |
| HNSW build takes hours on 10M vectors | `M` and `ef_construction` too high | Reduce `M` to 16; `ef_construction` to 100 for first benchmark |
| IVF-PQ returns poor recall at large `nprobe` | Quantisation error from too few subquantizers (`m`) | Increase `m`; ensure `d % m == 0` |
| Index built in RAM does not persist across restarts | Forgot to save FAISS index to disk | Call `faiss.write_index(index, path)` before process exit |
| Memory usage exceeds expectation for HNSW | Each node stores `M` bidirectional links; `M=32` doubles link storage | Use `M=16` for most workloads; only increase for extreme recall requirements |
| ANN latency spikes under concurrent queries | FAISS is not thread-safe on `IndexIVF` without cloning | Use `faiss.index_cpu_to_gpu()` per thread or wrap with a lock |
| LSH returns near-zero similarity for identical documents | Hash function collision probability too low | Increase number of hash tables `L` and bands |
| Recall degrades after adding new vectors to HNSW | HNSW graph connectivity decreases with many deletions | Rebuild index periodically; Qdrant handles this transparently |

### Diagnose each

```bash
# Measure recall@10 against exact KNN
python3 -I -c "
import faiss, numpy as np
d, n = 128, 100000
xb = np.random.rand(n, d).astype('float32')
xq = np.random.rand(100, d).astype('float32')

# Exact (ground truth)
flat = faiss.IndexFlatL2(d)
flat.add(xb)
_, I_exact = flat.search(xq, 10)

# HNSW
hnsw = faiss.IndexHNSWFlat(d, 16)
hnsw.add(xb)
_, I_hnsw = hnsw.search(xq, 10)

recall = np.mean([len(set(I_hnsw[i]) & set(I_exact[i])) / 10 for i in range(100)])
print(f'recall@10: {recall:.3f}')
"

# Check index memory usage
python3 -I -c "
import faiss
index = faiss.read_index('/path/to/index.faiss')
print('ntotal:', index.ntotal)
print('d:', index.d)
"
```

## Checkpoint

You're ready for the next module when you can, without looking anything up:

1. HNSW build time is O(N log N) while IVF-PQ build is O(N) plus training. When does IVF-PQ become the better choice?
2. What does `ef` control in HNSW search, and what is the recall-latency trade-off of increasing it?
3. Explain why `d % m == 0` is a hard constraint in IVF-PQ quantisation.
4. At what approximate vector count does exact KNN (FAISS flat) become impractical on a single CPU node?
5. What is recall@10 and how do you measure it on a held-out query set?
6. Why does ANNOY not support dynamic inserts, and what is the operational implication?
7. You have 500M vectors, 32GB RAM, and a p99 latency budget of 50ms. Which algorithm family is most appropriate and why?
8. What is the purpose of `nprobe` in IVF indexes, and what does it trade?
9. LSH uses min-hash for near-duplicate detection. What makes it unsuitable as a general-purpose semantic search index?

➡ Next: Module 3 — pgvector Deep Dive (`03-pgvector-deep-dive.md`)