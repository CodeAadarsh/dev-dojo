# Solution: Vector Clocks

## Complete Implementation

```python
# vector_clock.py

class VectorClock:
    NODE_ORDER = "ABCDEFGHIJKLMNOPQRSTUVWXYZ"

    def __init__(self, node_id: str, num_nodes: int, node_index: int = None):
        self.node_id = node_id
        self.num_nodes = num_nodes
        if node_index is not None:
            self.node_index = node_index
        else:
            self.node_index = self.NODE_ORDER.index(node_id)
        self.clock = [0] * num_nodes

    def increment(self) -> None:
        self.clock[self.node_index] += 1

    def send_event(self) -> list:
        self.clock[self.node_index] += 1
        return list(self.clock)

    def receive_event(self, msg_clock: list) -> None:
        for i in range(self.num_nodes):
            self.clock[i] = max(self.clock[i], msg_clock[i])
        self.clock[self.node_index] += 1

    def compare(self, other: "VectorClock") -> str:
        a, b = self.clock, other.clock
        if a == b:
            return "equal"
        a_lte_b = all(a[i] <= b[i] for i in range(self.num_nodes))
        b_lte_a = all(b[i] <= a[i] for i in range(self.num_nodes))
        if a_lte_b and not b_lte_a:
            return "before"
        if b_lte_a and not a_lte_b:
            return "after"
        return "concurrent"

    def merge_values(self, va, vc_a: list, vb, vc_b: list):
        if isinstance(va, list) and isinstance(vb, list):
            return sorted(set(va) | set(vb))
        if isinstance(va, int) and isinstance(vb, int):
            return max(va, vb)
        return vb

    def copy(self) -> "VectorClock":
        new_vc = VectorClock(self.node_id, self.num_nodes, self.node_index)
        new_vc.clock = list(self.clock)
        return new_vc

    def __repr__(self) -> str:
        return f"VC({self.node_id}, {self.clock})"
```

## Decision Walkthrough

### Why `send_event` increments before returning

Lamport's rule: a node must increment its clock on every event, including sends. The send_event increments first (recording the send as a local event), then returns a snapshot. The snapshot is what gets attached to the outgoing message. If we returned first and incremented after, the recipient would see the pre-send clock value.

### Why `receive_event` increments last

The merge (element-wise max) must happen before the increment. If we incremented first, we'd inflate our slot above the max of received values, which is correct — but the max merge must include the message's value for our slot too. The standard rule: `max()` all slots, then increment own slot.

### Why `compare` checks both directions

A < B requires: every slot of A ≤ B AND at least one is strictly less. We check both `a_lte_b` and `b_lte_a`. If `a_lte_b` is true but `b_lte_a` is false, then A has at least one strictly-smaller slot → "before". The `a == b` check is separate to return "equal" cleanly.

### Why merge_values uses set union for lists

For a shopping cart, the semantically correct merge of two concurrent versions is to take the union — never discard items. A user added "pen" on one replica and "music" on another; both should appear. This matches Dynamo's recommended reconciliation for shopping carts.

## Production Pitfalls

1. **Vector clock metadata bloat**: with 1000 microservices, vector clocks become 1000-element vectors. Production systems use **dotted version vectors** (which compact causality tracking to only the nodes that actually touched a key) or plausible clocks.

2. **Clock growth on restarts**: if a node crashes and restarts with a fresh clock (starting from zero), it looks causally "before" all existing versions. Node IDs must be durable (not regenerated on restart). Use stable names or UUIDs persisted to disk.

3. **Time-to-live on idempotency keys**: if the vector clock store has a TTL and the TTL expires before a conflict is resolved, old conflicts resurface as new writes. Set TTL > your maximum recovery window.

4. **merge_values must be commutative and associative**: `merge(a, b) == merge(b, a)`. If your merge is not commutative, different replicas will converge to different values depending on merge order — the entire point of CRDTs and concurrent reconciliation is commutativity.
