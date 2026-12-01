#!/usr/bin/env bash
set -euo pipefail

WORK="$HOME/.kube-dojo-work/vector-databases/04-hybrid-search-rrf"
mkdir -p "$WORK"

# Generate all data and harness files via Python
cat > "$WORK/generate.py" << 'PYEOF'
import json, pickle, math, random, os
import numpy as np

work = os.path.dirname(os.path.abspath(__file__))
rng = random.Random(99)
np_rng = np.random.default_rng(99)

# --- Corpus ---
topics = [
    ("kubernetes", ["pod", "node", "scheduler", "kubelet", "deployment", "replica", "namespace", "service", "ingress", "configmap"]),
    ("vector", ["embedding", "similarity", "cosine", "distance", "index", "hnsw", "ann", "recall", "dimension", "search"]),
    ("observability", ["metric", "trace", "log", "alert", "dashboard", "prometheus", "grafana", "span", "latency", "error"]),
    ("security", ["rbac", "policy", "token", "certificate", "tls", "vault", "secret", "admission", "opa", "audit"]),
    ("networking", ["service", "ingress", "mesh", "istio", "envoy", "loadbalancer", "dns", "routing", "proxy", "gateway"]),
]

corpus = []
for doc_id in range(500):
    topic_idx = doc_id % len(topics)
    topic_name, keywords = topics[topic_idx]
    n_kw = rng.randint(3, 6)
    chosen_kw = rng.sample(keywords, n_kw)
    extra_words = ["the", "a", "in", "on", "with", "and", "for", "to", "is", "are"]
    words = []
    for kw in chosen_kw:
        words += [kw] + rng.sample(extra_words, rng.randint(1, 3))
    rng.shuffle(words)
    content = " ".join(words)
    tokens  = [w for w in content.split() if w not in {"the","a","in","on","with","and","for","to","is","are"}]
    corpus.append({"id": doc_id, "topic": topic_name, "content": content, "tokens": tokens})

with open(os.path.join(work, "corpus.json"), "w") as f:
    json.dump(corpus, f)

# --- Dense embeddings ---
def make_topic_emb(topic_idx, dim=128):
    base = np_rng.standard_normal(dim)
    base[topic_idx * (dim // len(topics)):(topic_idx + 1) * (dim // len(topics))] += 3.0
    n = np.linalg.norm(base)
    return base / n

embeddings = np.zeros((500, 128), dtype=np.float32)
for doc in corpus:
    topic_idx = doc["id"] % len(topics)
    base = make_topic_emb(topic_idx)
    noise = np_rng.standard_normal(128).astype(np.float32) * 0.3
    v = base + noise
    v = v / np.linalg.norm(v)
    embeddings[doc["id"]] = v

np.save(os.path.join(work, "embeddings.npy"), embeddings)

# --- Queries ---
query_templates = [
    ("kubernetes pods scheduling", 0),
    ("pod replica deployment", 0),
    ("kubelet node assignment", 0),
    ("namespace service routing", 0),
    ("vector similarity search", 1),
    ("embedding cosine distance", 1),
    ("ann hnsw recall index", 1),
    ("dimensionality reduction", 1),
    ("metrics tracing logs", 2),
    ("prometheus grafana dashboard", 2),
    ("latency error alerting", 2),
    ("span trace observability", 2),
    ("rbac token policy", 3),
    ("tls certificate vault secret", 3),
    ("admission opa security", 3),
    ("audit log rbac", 3),
    ("ingress mesh routing", 4),
    ("envoy proxy loadbalancer", 4),
    ("dns service discovery", 4),
    ("istio gateway networking", 4),
]

queries = []
query_embs = np.zeros((20, 128), dtype=np.float32)
for qid, (qtext, topic_idx) in enumerate(query_templates):
    tokens = [t for t in qtext.split() if len(t) > 2]
    queries.append({"id": qid, "text": qtext, "tokens": tokens, "topic": topics[topic_idx][0]})
    base = make_topic_emb(topic_idx)
    noise = np_rng.standard_normal(128).astype(np.float32) * 0.1
    v = base + noise
    query_embs[qid] = v / np.linalg.norm(v)

with open(os.path.join(work, "queries.json"), "w") as f:
    json.dump(queries, f)
np.save(os.path.join(work, "query_embeddings.npy"), query_embs)

# --- Qrels ---
qrels = {}
for q in queries:
    topic_idx = topics.index(next(t for t in topics if t[0] == q["topic"]))
    qrels[q["id"]] = {}
    for doc in corpus:
        doc_topic = doc["id"] % len(topics)
        if doc_topic == topic_idx:
            # grade 2 or 3 for same topic
            kw_overlap = len(set(q["tokens"]) & set(doc["tokens"]))
            grade = min(3, kw_overlap)
            if grade > 0:
                qrels[q["id"]][doc["id"]] = grade

with open(os.path.join(work, "qrels.json"), "w") as f:
    json.dump({str(k): {str(dk): dv for dk, dv in v.items()} for k, v in qrels.items()}, f)

# --- BM25 index ---
try:
    from rank_bm25 import BM25Okapi
    bm25 = BM25Okapi([doc["tokens"] for doc in corpus])
    with open(os.path.join(work, "bm25_index.pkl"), "wb") as f:
        pickle.dump(bm25, f)
    print("BM25 index built")
except ImportError:
    # write a stub so the harness can detect missing dep
    with open(os.path.join(work, "bm25_index.pkl"), "wb") as f:
        pickle.dump(None, f)
    print("rank_bm25 not installed — install it: pip install rank-bm25")

# --- HNSW index ---
try:
    import hnswlib
    idx = hnswlib.Index(space="ip", dim=128)
    idx.init_index(max_elements=500, ef_construction=200, M=16)
    idx.add_items(embeddings)
    idx.set_ef(100)
    idx.save_index(os.path.join(work, "hnsw_index.bin"))
    print("HNSW index built")
except ImportError:
    print("hnswlib not installed — install it: pip install hnswlib")

print("Done. Data files written to:", work)
PYEOF

python3 -I "$WORK/generate.py"

# Write rrf_search.py stub
cat > "$WORK/rrf_search.py" << 'PYEOF'
"""
Implement rrf_fusion() below.
This module is imported by test_ndcg.py — do not change function signatures.
"""
import os, json, pickle
import numpy as np

work = os.path.dirname(os.path.abspath(__file__))


def rrf_fusion(dense_ranked: list, sparse_ranked: list, k: int = 60) -> list:
    """
    Merge two ranked lists using Reciprocal Rank Fusion.
    Both lists contain integer doc IDs, ordered best-first (rank 1 = index 0).
    Returns a merged list of doc IDs ordered by descending RRF score.
    """
    # TODO: implement RRF
    raise NotImplementedError("Implement rrf_fusion in rrf_search.py")
PYEOF

# Write test harness
cat > "$WORK/test_ndcg.py" << 'PYEOF'
#!/usr/bin/env python3
"""Test harness for hybrid search NDCG evaluation. Do not modify."""
import os, sys, json, pickle, math
import numpy as np

work = os.path.dirname(os.path.abspath(__file__))

try:
    import hnswlib
except ImportError:
    print("hnswlib not installed: pip install hnswlib", file=sys.stderr)
    sys.exit(2)

try:
    from rank_bm25 import BM25Okapi
except ImportError:
    print("rank_bm25 not installed: pip install rank-bm25", file=sys.stderr)
    sys.exit(2)

from rrf_search import rrf_fusion

corpus       = json.load(open(os.path.join(work, "corpus.json")))
queries      = json.load(open(os.path.join(work, "queries.json")))
qrels        = json.load(open(os.path.join(work, "qrels.json")))
embeddings   = np.load(os.path.join(work, "embeddings.npy"))
query_embs   = np.load(os.path.join(work, "query_embeddings.npy"))

with open(os.path.join(work, "bm25_index.pkl"), "rb") as f:
    bm25 = pickle.load(f)

if bm25 is None:
    print("BM25 index is None — run generate.py with rank_bm25 installed", file=sys.stderr)
    sys.exit(2)

hnsw = hnswlib.Index(space="ip", dim=128)
hnsw.load_index(os.path.join(work, "hnsw_index.bin"), max_elements=500)
hnsw.set_ef(100)

k_ret = 50   # retrieve 50, evaluate at 10


def dcg(rels):
    return sum((2**r - 1) / math.log2(i + 2) for i, r in enumerate(rels))


def ndcg_at_k(retrieved_ids, relevant_dict, k=10):
    retrieved_rels = [int(relevant_dict.get(str(did), 0)) for did in retrieved_ids[:k]]
    ideal_rels = sorted(relevant_dict.values(), key=lambda x: -int(x))[:k]
    ideal_rels = [int(r) for r in ideal_rels]
    if not any(r > 0 for r in ideal_rels):
        return 1.0
    idcg = dcg(ideal_rels)
    if idcg == 0:
        return 0.0
    return dcg(retrieved_rels) / idcg


ndcg_scores = []
for q in queries:
    qid = str(q["id"])
    rel = qrels.get(qid, {})

    # dense
    dense_labels, _ = hnsw.knn_query(query_embs[q["id"]].reshape(1, -1), k=k_ret)
    dense_ranked = dense_labels[0].tolist()

    # sparse
    bm25_scores  = bm25.get_scores(q["tokens"])
    sparse_ranked = bm25_scores.argsort()[::-1][:k_ret].tolist()

    # hybrid
    merged = rrf_fusion(dense_ranked, sparse_ranked, k=60)

    score = ndcg_at_k(merged, rel, k=10)
    ndcg_scores.append(score)

mean_ndcg = sum(ndcg_scores) / len(ndcg_scores)
print(f"NDCG@10 (hybrid RRF) = {mean_ndcg:.4f}  over {len(queries)} queries")

if mean_ndcg >= 0.80:
    print("PASS: NDCG@10 >= 0.80")
    sys.exit(0)
else:
    print(f"FAIL: NDCG@10 = {mean_ndcg:.4f} < 0.80 — check your rrf_fusion implementation")
    sys.exit(1)
PYEOF
chmod +x "$WORK/test_ndcg.py"

echo ""
echo "Work directory ready: $WORK"
echo "Files: corpus.json, embeddings.npy, queries.json, query_embeddings.npy, qrels.json,"
echo "       bm25_index.pkl, hnsw_index.bin, rrf_search.py (edit this), test_ndcg.py"
echo ""
echo "Edit rrf_search.py, then test:"
echo "  python3 $WORK/test_ndcg.py"
