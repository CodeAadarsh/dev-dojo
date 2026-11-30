#!/usr/bin/env bash
set -euo pipefail

WORK="$HOME/.kube-dojo-work/vector-databases/06-embedding-cache-hit-rate"
mkdir -p "$WORK"

# Generate workload
python3 -I - << 'PYEOF'
import json, os, random, math

work = os.path.expanduser("~/.kube-dojo-work/vector-databases/06-embedding-cache-hit-rate")
rng = random.Random(123)

# 350 unique texts
unique_texts = [
    f"The {adj} {noun} uses {verb} to {target}."
    for adj in ["distributed", "scalable", "reliable", "fault-tolerant", "high-performance",
                "cloud-native", "containerised", "resilient", "stateful", "ephemeral"]
    for noun in ["system", "service", "pipeline", "database", "cache",
                 "index", "cluster", "worker", "proxy", "gateway"]
    for verb in ["HNSW", "IVFFlat", "BM25", "RRF"]
    for target in ["serve queries"]
][:350]

# Zipf-like distribution: text[0] requested most, text[349] requested least
def zipf_weight(rank: int, s: float = 1.2) -> float:
    return 1.0 / ((rank + 1) ** s)

weights = [zipf_weight(i) for i in range(len(unique_texts))]
total_w = sum(weights)
weights = [w / total_w for w in weights]

workload = rng.choices(unique_texts, weights=weights, k=1000)

with open(os.path.join(work, "workload.json"), "w") as f:
    json.dump(workload, f)

unique_in_workload = len(set(workload))
print(f"Generated workload: 1000 requests, {unique_in_workload} unique texts")
PYEOF

# Write cache stub
cat > "$WORK/embedding_cache.py" << 'PYEOF'
"""
Implement EmbeddingCache with LRU eviction and TTL.
Pure Python only — no external dependencies.
"""
from collections import OrderedDict
import time


class EmbeddingCache:
    def __init__(self, maxsize: int = 512, ttl_seconds: float = 3600.0):
        # TODO: initialise data structures for LRU cache with TTL
        raise NotImplementedError("Implement EmbeddingCache.__init__")

    def get(self, text: str):
        """Return cached embedding list or None if not cached or expired."""
        # TODO: implement get with LRU promotion and TTL check
        raise NotImplementedError("Implement EmbeddingCache.get")

    def set(self, text: str, embedding: list) -> None:
        """Store embedding. Evict LRU if at capacity."""
        # TODO: implement set with LRU eviction
        raise NotImplementedError("Implement EmbeddingCache.set")

    @property
    def hit_rate(self) -> float:
        """hits / (hits + misses), 0.0 if no requests."""
        # TODO: implement hit rate property
        raise NotImplementedError("Implement EmbeddingCache.hit_rate")
PYEOF

# Write test harness
cat > "$WORK/test_cache.py" << 'PYEOF'
#!/usr/bin/env python3
"""Test harness for EmbeddingCache. Do not modify."""
import os, sys, json
import numpy as np

work = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, work)

from embedding_cache import EmbeddingCache

workload = json.load(open(os.path.join(work, "workload.json")))

cache = EmbeddingCache(maxsize=512, ttl_seconds=3600.0)

rng = np.random.default_rng(42)
model_calls = 0

for text in workload:
    result = cache.get(text)
    if result is None:
        # simulate model call
        emb = rng.standard_normal(128).tolist()
        cache.set(text, emb)
        model_calls += 1

hit_rate = cache.hit_rate
print(f"Total requests : {len(workload)}")
print(f"Model calls    : {model_calls}")
print(f"Cache hits     : {len(workload) - model_calls}")
print(f"Hit rate       : {hit_rate:.4f}")

if hit_rate >= 0.60:
    print("PASS: hit rate >= 0.60")
    sys.exit(0)
else:
    print(f"FAIL: hit rate {hit_rate:.4f} < 0.60")
    sys.exit(1)
PYEOF
chmod +x "$WORK/test_cache.py"

echo ""
echo "Work directory ready: $WORK"
echo "Files: workload.json, embedding_cache.py (edit this), test_cache.py"
echo ""
echo "Edit embedding_cache.py, then test:"
echo "  python3 $WORK/test_cache.py"
