# Challenge 6 — Embedding LRU Cache with 60% Hit Rate

## Situation

Embedding inference is expensive: ~1–10 ms per input on a fast server, up to 100 ms on a cold CPU. In production RAG systems, many queries share repeated phrases, boilerplate, and common passages. Caching embeddings by input text prevents redundant inference calls.

The test workload issues 1,000 embedding requests drawn from a pool of ~350 unique texts, with a Zipf distribution (popular texts are requested far more often than others). Without a cache, every request calls the model. With a correct LRU cache, hit rate will exceed 60%.

## Work Directory

```
~/.kube-dojo-work/vector-databases/06-embedding-cache-hit-rate/
├── workload.json     # list of 1000 input texts (with repeats)
├── embedding_cache.py  # YOUR TASK: implement EmbeddingCache here
└── test_cache.py     # test harness — do not modify
```

## Task

Edit `embedding_cache.py`. Implement the `EmbeddingCache` class:

```python
class EmbeddingCache:
    def __init__(self, maxsize: int = 512, ttl_seconds: float = 3600.0):
        ...

    def get(self, text: str) -> list | None:
        """Return cached embedding or None if not cached / expired."""
        ...

    def set(self, text: str, embedding: list) -> None:
        """Cache the embedding for text. Evict LRU entry if at capacity."""
        ...

    @property
    def hit_rate(self) -> float:
        """Return hits / (hits + misses). 0.0 if no requests yet."""
        ...
```

Requirements:
- Pure Python, no external dependencies.
- LRU eviction: when at `maxsize`, evict the least-recently-used entry.
- TTL: entries expire after `ttl_seconds` seconds of inactivity from last access.
- Thread-safety is NOT required.

## Running

```bash
python3 ~/.kube-dojo-work/vector-databases/06-embedding-cache-hit-rate/test_cache.py
```

## Verification

```bash
bash challenges/06-embedding-cache-hit-rate/verify.sh
```

The verifier runs `test_cache.py` and checks that the reported hit rate is >= 0.60.

## Notes

- Use `collections.OrderedDict` to implement LRU: `move_to_end` on access, `popitem(last=False)` to evict LRU.
- Use `time.monotonic()` for TTL checks (not `time.time()`, to handle clock adjustments).
- The test workload uses `maxsize=512, ttl_seconds=3600` — your implementation must respect these.
- Hit rate = cache_hits / (cache_hits + cache_misses). Only `get()` increments these counters.
