# Challenge 05 — Consistent Hash Ring with Virtual Nodes

A new team member notices that after adding a 4th node to your 3-node Memcached cluster, 73% of keys moved. They used `hash(key) % N` routing. Now every request is a cache miss for the first hour. The on-call engineer is not happy.

You need to implement consistent hashing with virtual nodes so that adding a node moves only ~25% of keys (1/N of the total), and load is distributed within ±10% across all nodes.

## Mission

Implement `ConsistentHashRing` in `hash_ring.py` so all verifier tests pass.

### What `verify.sh` checks

1. Keys are assigned to nodes deterministically
2. Adding 1 node to a 3-node ring moves ≤ 35% of keys (should be ~25%)
3. Removing 1 node from a 4-node ring moves ≤ 35% of keys (should be ~25%)
4. Load distribution with V=150 virtual nodes: each node's load is within ±15% of 1/N
5. Node lookup is O(log N) using binary search (not linear scan)
6. A node with capacity=2 and V=150 gets approximately 2× the keys of a node with capacity=1

## Setup

```bash
bash courses/course-39-distributed-systems/challenges/05-consistent-hash-ring/setup.sh
cd ~/.kube-dojo-work/course-39/05-consistent-hash-ring
python3 -m venv .venv && . .venv/bin/activate && pip install pytest
.venv/bin/pytest tests/ -v
```

## The API

```python
ring = ConsistentHashRing(virtual_nodes=150)
ring.add_node("node-a", capacity=1)
ring.add_node("node-b", capacity=1)
ring.add_node("node-c", capacity=2)   # gets 2x the keys

node = ring.get_node("some_key")      # O(log N) lookup
ring.remove_node("node-b")

# After remove, re-route keys:
for key in all_keys:
    new_node = ring.get_node(key)     # affected keys move to node-a or node-c
```

## Implementation Notes

The ring stores `(hash_position, node_name)` tuples in a sorted list. For V virtual nodes per real node, you create V different hash positions:

```python
for i in range(virtual_nodes * capacity):
    pos = hash(f"{node_name}:{i}") % (2**32)
    # insert (pos, node_name) into sorted ring
```

Lookup: hash the key, binary search for the first position ≥ hash(key) (wrapping around if needed).

Use `hashlib.md5(s.encode()).hexdigest()` and take the first 8 hex chars as `int(h, 16)` for the hash position. This gives consistent, well-distributed hashes.
