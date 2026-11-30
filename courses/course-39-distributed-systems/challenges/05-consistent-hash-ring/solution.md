# Solution: Consistent Hash Ring

## Complete Implementation

```python
import bisect
import hashlib
from typing import Optional


class ConsistentHashRing:
    def __init__(self, virtual_nodes: int = 150):
        self.virtual_nodes = virtual_nodes
        self.ring: list = []          # sorted list of (position, node_name)
        self.nodes: dict = {}         # node_name → capacity

    def _hash(self, key: str) -> int:
        h = hashlib.md5(key.encode()).hexdigest()[:8]
        return int(h, 16)

    def add_node(self, node_name: str, capacity: int = 1) -> None:
        self.nodes[node_name] = capacity
        for i in range(self.virtual_nodes * capacity):
            pos = self._hash(f"{node_name}:{i}")
            bisect.insort(self.ring, (pos, node_name))

    def remove_node(self, node_name: str) -> None:
        if node_name not in self.nodes:
            return
        capacity = self.nodes.pop(node_name)
        for i in range(self.virtual_nodes * capacity):
            pos = self._hash(f"{node_name}:{i}")
            idx = bisect.bisect_left(self.ring, (pos, node_name))
            if idx < len(self.ring) and self.ring[idx] == (pos, node_name):
                del self.ring[idx]

    def get_node(self, key: str) -> Optional[str]:
        if not self.ring:
            return None
        h = self._hash(key)
        idx = bisect.bisect_right(self.ring, (h, chr(0x10FFFF)))
        if idx >= len(self.ring):
            idx = 0
        return self.ring[idx][1]
```

## Decision Walkthrough

### Why `bisect.insort` for O(log N) insertion

The ring is a sorted list. `bisect.insort` finds the correct position in O(log N) and inserts in O(N) (shifting). For a ring of 3 nodes × 150 vnodes = 450 entries, O(N) insertion is fine. For very large rings (1000+ nodes × 300 vnodes), use a balanced BST (e.g., `sortedcontainers.SortedList`).

### Why capacity scales virtual nodes linearly

If node A has capacity=1 (150 positions) and node B has capacity=2 (300 positions), B occupies 300/(150+300) = 66.7% of the ring. With uniform key distribution, B gets ~66.7% of keys, which is 2× A's share. This scales linearly with capacity.

### The wrap-around case

`bisect_right(ring, (hash_key, ჿFF))` finds the first ring entry with position > hash_key. The `ჿFF` sentinel ensures we find positions strictly after the key's hash. If the hash falls after the last ring entry (hash > max ring position), `idx == len(ring)` — wrap to `ring[0]` to simulate the circular ring.

## Production Pitfalls

1. **Hash function collisions**: with many vnodes, two vnodes may hash to the same position. The tuple `(position, node_name)` is used as the ring key, so ties are broken by node name (lexicographic). Ensure your hash function's collision probability is acceptably low for your V×N ring size.

2. **Ring rebuilds**: in production (Cassandra), the token ring is stored in gossip state and cached in memory. Rebuilding it on every request is O(V×N). Cache the ring and invalidate only when membership changes.

3. **Hotspot even with vnodes**: V=150 gives ~±15% load variance. For more uniform distribution, use V=256 or higher, or use a jitter-based approach (Cassandra's "new token allocation algorithm" uses a statistical optimization to minimize load variance).
