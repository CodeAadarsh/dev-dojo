# Challenge 01 — Vector Clocks: Merge Concurrent Updates

A DynamoDB-inspired KV store replica has just returned two conflicting versions of `cart:user_42`:

```
Replica A: { items: ["book", "pen"] }, VC: {A: 3, B: 1, C: 0}
Replica B: { items: ["book", "music"] }, VC: {A: 2, B: 2, C: 0}
```

Neither version dominates the other — these updates happened concurrently. Your merge logic must detect the conflict and produce a reconciled result.

This is not a toy problem. Amazon's internal Dynamo implementation spent significant engineering effort on exactly this — deciding when two versions are causally related (safe to discard the older) versus concurrent (need merge). Getting it wrong means silently losing user data.

## Mission

Implement a `VectorClock` class in `vector_clock.py` that passes all tests. The verifier runs the test file created by `setup.sh` plus hidden tests covering edge cases.

### What `verify.sh` checks

1. `VectorClock.__init__(node_id, num_nodes)` creates a zero vector, correct length
2. `VectorClock.increment()` increments only the clock owner's slot
3. `VectorClock.send_event()` returns a copy of the clock (snapshot for attaching to messages)
4. `VectorClock.receive_event(msg_clock)` correctly merges: each slot = max(local, received), then increments owner's slot
5. `VectorClock.compare(other)` returns `"before"`, `"after"`, `"concurrent"`, or `"equal"` correctly
6. `VectorClock.merge_values(va, vc_a, vb, vc_b)` returns the reconciled value for concurrent versions (union for lists, your choice for other types)
7. Full causal chain: 3-node scenario with specific message exchanges matches expected final clock vectors
8. Concurrent detection: writes on two nodes with no cross-communication must be detected as concurrent

## Context

### Setup

```bash
bash courses/course-39-distributed-systems/challenges/01-vector-clock-reconcile/setup.sh
cd ~/.kube-dojo-work/course-39/01-vector-clock-reconcile
python3 -m venv .venv && . .venv/bin/activate && pip install pytest
```

### Run tests

```bash
cd ~/.kube-dojo-work/course-39/01-vector-clock-reconcile
.venv/bin/pytest tests/ -v
```

### Verify

```bash
bash courses/course-39-distributed-systems/challenges/01-vector-clock-reconcile/verify.sh
```

## Why This Matters

Distributed databases handle concurrent writes in one of three ways:
1. **Last-write-wins (LWW)**: discard the older timestamp — simple but loses data
2. **Vector-clock conflict detection + application merge**: detect which versions are causally related vs concurrent, present conflicts to the application for semantic resolution
3. **CRDTs**: design data types where any concurrent merge is commutative

Vector clocks are the foundation of option 2. If your comparison logic is wrong, the database silently discards valid writes. If your merge is wrong, you corrupt data. This is the actual code path that caused the Riak "data appeared to vanish" class of bugs circa 2012.

## The VectorClock API

```python
vc = VectorClock(node_id="A", num_nodes=3)
# node_id: which node this clock belongs to
# num_nodes: total number of nodes (determines vector length)

vc.increment()
# increments vc[self.node_index] by 1

msg_vc = vc.send_event()
# returns a copy of current clock (attach to outgoing message)

vc.receive_event(msg_clock: list[int])
# msg_clock: the clock vector from the received message
# updates: vc[i] = max(vc[i], msg_clock[i]) for all i, then increments own slot

vc.compare(other: VectorClock) -> str
# returns "before" | "after" | "concurrent" | "equal"

vc.merge_values(va, vc_a, vb, vc_b) -> any
# given concurrent values va (from clock vc_a) and vb (from clock vc_b),
# returns the merged result. For lists: union. For ints: max.
```

## Comparison Rules (critical — read carefully)

Given vector A and vector B:

```
A == B:    A[i] == B[i]  for all i
A < B:     A[i] <= B[i]  for all i  AND  A[j] < B[j]  for some j
A > B:     B < A
concurrent: neither A < B nor A > B nor A == B
```

The compare method on `self` vs `other`:
- `"before"` if `self < other`
- `"after"` if `self > other`
- `"concurrent"` if neither dominates
- `"equal"` if identical
