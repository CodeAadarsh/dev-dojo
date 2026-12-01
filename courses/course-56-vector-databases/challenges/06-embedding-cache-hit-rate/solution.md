# Solution — Embedding LRU Cache

## Implementation

```python
from collections import OrderedDict
import time


class EmbeddingCache:
    def __init__(self, maxsize: int = 512, ttl_seconds: float = 3600.0):
        self._store: OrderedDict = OrderedDict()
        self._maxsize = maxsize
        self._ttl = ttl_seconds
        self._hits = 0
        self._misses = 0

    def get(self, text: str):
        if text not in self._store:
            self._misses += 1
            return None
        embedding, inserted_at = self._store[text]
        if time.monotonic() - inserted_at > self._ttl:
            del self._store[text]
            self._misses += 1
            return None
        self._store.move_to_end(text)   # promote to MRU position
        self._hits += 1
        return embedding

    def set(self, text: str, embedding: list) -> None:
        if text in self._store:
            self._store.move_to_end(text)
        else:
            if len(self._store) >= self._maxsize:
                self._store.popitem(last=False)  # evict LRU
        self._store[text] = (embedding, time.monotonic())

    @property
    def hit_rate(self) -> float:
        total = self._hits + self._misses
        return self._hits / total if total > 0 else 0.0
```

## Why This Achieves > 60% Hit Rate

The workload is Zipf-distributed over 350 unique texts with 1000 requests total. With `maxsize=512`, the cache can hold all 350 unique texts simultaneously — eviction never actually happens. After the first time each unique text is requested (at most 350 misses), every subsequent request for it is a hit. The Zipf distribution ensures popular texts accumulate many hits per miss. The expected hit rate with no eviction is approximately `(1000 - 350) / 1000 = 65%`.

## OrderedDict LRU Pattern

```
OrderedDict acts as a doubly-linked list + hash map:
- move_to_end(key): O(1) — promotes key to MRU end
- popitem(last=False): O(1) — removes LRU entry from front
- __setitem__: O(1) — appends to MRU end
- __contains__ / __getitem__: O(1)
```

This gives O(1) for all cache operations — the standard LRU cache implementation pattern in Python before `functools.lru_cache` was added.
