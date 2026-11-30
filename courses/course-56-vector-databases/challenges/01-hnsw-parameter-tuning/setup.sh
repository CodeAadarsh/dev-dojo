#!/usr/bin/env bash
set -euo pipefail

WORK="$HOME/.kube-dojo-work/vector-databases/01-hnsw-parameter-tuning"
mkdir -p "$WORK"

# Write the corpus generation + test harness Python script
cat > "$WORK/generate.py" << 'PYEOF'
import numpy as np

rng = np.random.default_rng(42)

n_corpus = 10000
n_queries = 100
dim = 1536

corpus = rng.standard_normal((n_corpus, dim)).astype(np.float32)
norms = np.linalg.norm(corpus, axis=1, keepdims=True)
corpus = corpus / norms

queries = rng.standard_normal((n_queries, dim)).astype(np.float32)
qnorms = np.linalg.norm(queries, axis=1, keepdims=True)
queries = queries / qnorms

# ground truth: exact KNN using dot product (cosine after L2-norm)
k = 10
ground_truth = np.zeros((n_queries, k), dtype=np.int32)
for i, q in enumerate(queries):
    scores = corpus @ q
    ground_truth[i] = np.argsort(scores)[::-1][:k]

np.save("corpus.npy", corpus)
np.save("queries.npy", queries)
np.save("ground_truth.npy", ground_truth)
print("Generated: corpus.npy, queries.npy, ground_truth.npy")
PYEOF

# Write the params file with default (low) values
cat > "$WORK/params.json" << 'EOF'
{
  "ef_construction": 64,
  "M": 8,
  "ef_search": 50
}
EOF

# Write the test harness
cat > "$WORK/test_recall.py" << 'PYEOF'
#!/usr/bin/env python3
import json, sys, os
import numpy as np

work = os.path.dirname(os.path.abspath(__file__))

try:
    import hnswlib
except ImportError:
    print("hnswlib not installed. Run: pip install hnswlib numpy", file=sys.stderr)
    sys.exit(2)

corpus       = np.load(os.path.join(work, "corpus.npy"))
queries      = np.load(os.path.join(work, "queries.npy"))
ground_truth = np.load(os.path.join(work, "ground_truth.npy"))

with open(os.path.join(work, "params.json")) as f:
    params = json.load(f)

ef_construction = int(params.get("ef_construction", 64))
M               = int(params.get("M", 8))
ef_search       = int(params.get("ef_search", 50))
k               = 10

if ef_search < k:
    print(f"ERROR: ef_search ({ef_search}) must be >= k ({k})", file=sys.stderr)
    sys.exit(1)

n, dim = corpus.shape
print(f"Building HNSW index: n={n}, dim={dim}, ef_construction={ef_construction}, M={M}")

index = hnswlib.Index(space="ip", dim=dim)
index.init_index(max_elements=n, ef_construction=ef_construction, M=M)
index.add_items(corpus)
index.set_ef(ef_search)

print(f"Querying {len(queries)} queries with ef_search={ef_search}, k={k}")
labels, _ = index.knn_query(queries, k=k)

hits = 0
total = len(queries) * k
for i in range(len(queries)):
    gt = set(ground_truth[i].tolist())
    ret = set(labels[i].tolist())
    hits += len(gt & ret)

recall = hits / total
print(f"recall@{k} = {recall:.4f}")

if recall >= 0.95:
    print("PASS: recall@10 >= 0.95")
    sys.exit(0)
else:
    print(f"FAIL: recall@10 = {recall:.4f} < 0.95 — tune ef_construction, M, or ef_search")
    sys.exit(1)
PYEOF
chmod +x "$WORK/test_recall.py"

# Generate the data
cd "$WORK" && python3 -I "$WORK/generate.py"

echo ""
echo "Work directory ready: $WORK"
echo "Files: corpus.npy, queries.npy, ground_truth.npy, params.json, test_recall.py"
echo ""
echo "Edit params.json, then test with:"
echo "  python3 $WORK/test_recall.py"
