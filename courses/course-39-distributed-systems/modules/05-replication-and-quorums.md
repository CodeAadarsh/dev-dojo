# Replication and Quorums

The original DynamoDB paper (DeCandia et al., SOSP 2007) described a system designed around a simple insight: for Amazon's shopping cart use case, **always-writable** was more valuable than **always-consistent**. The design — leaderless replication with sloppy quorums and hinted handoff — became the blueprint for Cassandra, Riak, and an entire generation of "eventually consistent" databases. This module makes that design precise: the quorum math, its failure modes, the anti-entropy mechanisms that repair divergence, and when this model breaks.

---

## 1. Leader-Follower (Primary-Secondary) Replication

The classic model: one node is the **primary** (or leader), all writes go to it, the primary replicates to **secondaries** (followers).

### Synchronous vs Asynchronous Replication

```
Synchronous replication:
  Client ──► Primary ──► (wait for ACK) ──► Secondary 1
                                        ──► Secondary 2
  Return success only when all secondaries ACK.
  
  Durability: high (no acknowledged write is lost even if primary crashes)
  Latency: adds one RTT to the secondary farthest from the primary
  Availability: if secondary is slow/down, primary blocks writes

Asynchronous replication:
  Client ──► Primary ──► return success
                │
                └──► (async) Secondary 1 (may lag by ms to minutes)
                └──► (async) Secondary 2
  
  Durability: writes acknowledged before they reach secondaries; crash of primary
              after ACK but before async replication = data loss
  Latency: minimal (primary does not wait)
  Availability: secondaries can lag/fail without blocking writes
```

**Semi-synchronous** (MySQL default): wait for ACK from at least one secondary. This prevents zero-replica data loss while not blocking on all secondaries.

### Replication Lag

Asynchronous replication introduces lag: the time between a write being acknowledged and it being visible on a secondary. Sources:
- Network bandwidth between primary and secondary
- Secondary processing speed (write throughput of secondary's storage engine)
- Large transactions (must be fully committed on primary before replication starts)

```
Primary:   t=0 commit X=5 → ACK to client
           t=1 replicate X=5 → starts
           t=10 replicate X=5 → arrives at secondary

Secondary: t=10 applies X=5

Client B reads from secondary between t=0 and t=10:
  sees X=4 (stale) → read-your-writes violated if B wrote X=5
```

Monitoring: `SHOW SLAVE STATUS` (MySQL) → `Seconds_Behind_Master`. Prometheus metric: `pg_replication_lag` (PostgreSQL).

---

## 2. Leaderless Replication (Dynamo Style)

In leaderless replication, **any node can accept writes for any key**. There is no leader. Clients (or a coordinator node) write to N replicas and read from R replicas, applying quorum math.

### Consistent Hashing to Assign Replicas

Each node and key is hashed onto a ring [0, 2^128). The N clockwise-adjacent nodes to a key's position are its replicas.

```
       Hash ring (0 to 2^128-1, simplified as 0-100):

              0/100
                │
       ─────────┼─────────
      │          │          │
  N4 (80)        │         N1 (20)
      │          │          │
  N3 (60) ───────┼─────── N2 (40)

Key K hashes to position 25.
Next 3 nodes clockwise: N2 (40), N3 (60), N4 (80).
Replicas for K: {N2, N3, N4}.
```

### Quorum Math

With N replicas, write quorum W, read quorum R:

```
Condition for consistent reads:  W + R > N

Example 1: N=3, W=2, R=2 → 4 > 3 ✓  (every read overlaps with every write)
Example 2: N=3, W=1, R=1 → 2 ≤ 3 ✗  (reads may miss writes entirely)
Example 3: N=5, W=3, R=3 → 6 > 5 ✓  (overlap = W+R-N = 1 node guaranteed)
Example 4: N=5, W=3, R=2 → 5 = 5 ✗  (not strictly greater; borderline)
```

**Availability math**: a write succeeds if at least W of N replicas are available.

```
P(write succeeds) = P(at least W of N replicas available)
                  = Σ(k=W to N) C(N,k) × p^k × (1-p)^(N-k)
where p = probability a single replica is available.

For p=0.99, N=3, W=2:
  P = C(3,2)×0.99²×0.01 + C(3,3)×0.99³
  = 3×0.9801×0.01 + 0.970299
  = 0.029403 + 0.970299
  = 0.9997 ← 99.97% availability
```

### Versioning with Vector Clocks (Dynamo)

When two nodes receive concurrent writes to the same key, they create **conflicting versions**. Dynamo uses vector clocks to track causality and detect conflicts:

```
Initial:  key=cart, value=[book], VC=[A:1]
Write on Node A: cart=[book, pen], VC=[A:2]
(before replication completes)
Write on Node B: cart=[book, music], VC=[B:1]

After replication:
  Node A sees: [A:2]=[book,pen] and [B:1]=[book,music]
  Neither dominates the other → CONFLICT

Client reads: receives both versions and their VCs
Client resolves: cart=[book, pen, music], VC=[A:2, B:1]
Client writes resolved version back.
```

DynamoDB's original design returned conflicting versions to the client for application-level resolution. The shopping cart example: the union of two carts (never discard items) is semantically correct.

Modern DynamoDB uses **last-write-wins (LWW)** with timestamps by default, discarding the conflict resolution burden from the application at the cost of potentially losing writes.

---

## 3. CRDTs: Multi-Leader Without Conflicts

Conflict-free Replicated Data Types (CRDTs) are data structures mathematically designed so that all concurrent updates can be merged without conflict — there is a **commutative, associative, idempotent** merge operation.

### G-Counter (Grow-only Counter)

Each node maintains a counter slot. The value is the sum of all slots:

```
State: { A: 3, B: 2, C: 5 }   ← each node increments only its own slot
Value: 3+2+5 = 10

Node A increments: { A: 4, B: 2, C: 5 }, value=11
Node B increments concurrently: { A: 3, B: 3, C: 5 }, value=11

Merge: { A: max(4,3)=4, B: max(2,3)=3, C: max(5,5)=5 }, value=12
Merged value is correct regardless of merge order.
```

### OR-Set (Observed-Remove Set)

Allows both add and remove operations without conflict. Each element is tagged with a unique ID when added. Removes send that ID, not the element itself. The merge takes the union of observed-add IDs minus the observed-remove IDs.

This avoids the classic "add-wins vs remove-wins" dilemma by tracking causality precisely.

**Production usage**: Riak's CRDT library, Redis (G-Counter for HLL cardinality estimation), collaborative editing (Figma, collaborative docs use CRDT variants).

---

## 4. Sloppy Quorums and Hinted Handoff

Standard quorums require that at least W of the **designated N replicas** acknowledge a write. During a network partition, the designated replicas may be unreachable. A **sloppy quorum** relaxes this: write to W **any** nodes in the ring, even if they're not in the designated N.

```
Key K: designated replicas = {N2, N3, N4}
N3 is unreachable.

Sloppy quorum write: write to N2, N4, and N5 (next node clockwise after N4)
N5 accepts the write but stores a **hint**: "this data belongs to N3; deliver when N3 recovers"

When N3 recovers:
  N5 sends the hinted data to N3 → N3 catches up
  N5 discards its hint replica
```

Sloppy quorums increase write availability (you can write even when designated replicas are down) at the cost of a weaker consistency guarantee: a read quorum from the designated replicas may miss the sloppy-written data until hinted handoff completes.

Cassandra calls this **hinted handoff** and enables it by default. Writes are delivered from the hint store (usually within seconds of the downed node recovering).

---

## 5. Anti-Entropy with Merkle Trees

Even with hinted handoff, replicas can diverge silently over time (bugs, races, hint delivery failures). **Anti-entropy** is a background reconciliation process that periodically compares replica data and repairs divergence.

A naive anti-entropy approach (read-then-compare all data) is O(data-size), which is too expensive. **Merkle trees** make it O(divergence):

```
Merkle Tree for a range of keys [0, 100]:

                   root_hash
                  /          \
         hash_L (0-50)    hash_R (51-100)
         /        \            /         \
  hash_1(0-25) hash_2(26-50) hash_3(51-75) hash_4(76-100)
     /   \       /   \
  h(k1) h(k2) h(k3) h(k4)
```

To compare two replicas:
1. Compare root hashes. If equal → all data matches.
2. If different → recurse: compare left child hashes, then right.
3. At each level, only recurse into subtrees with differing hashes.
4. Eventually identify the specific key ranges that differ, with O(log N) comparisons in the case of small divergence.

Cassandra rebuilds Merkle trees during `nodetool repair` (which should be run periodically, e.g., weekly). DynamoDB's storage layer uses Merkle-tree anti-entropy internally.

---

## 6. Read Repair

Read repair is a lazy anti-entropy mechanism: when a client reads and receives multiple versions (some stale), the coordinator repairs the stale replicas **in the foreground** (synchronous) or in the background:

```
Client reads key K from N2, N3, N4:
  N2 returns {value: "v2", VC: [A:2]}
  N3 returns {value: "v1", VC: [A:1]}  ← stale
  N4 returns {value: "v2", VC: [A:2]}

Coordinator picks {v2} as the latest version.
Returns v2 to client.
Background: sends write({v2}) to N3 → N3 is repaired.
```

Read repair is "eventual" — it only repairs keys that are actively read. Inactive keys accumulate stale data until `nodetool repair` or similar full anti-entropy runs.

---

## Debugging

**1. Monitor replica divergence with Merkle tree comparison (not just lag).** Replication lag (seconds behind) measures how fresh replicas are in the common case. Merkle tree comparison reveals silent divergence from past failures, undelivered hints, or bugs.

**2. Test quorum behavior under partial failure.** Run your system with W=2, R=2, N=3 and kill one replica. Writes should still succeed (W=2, 2 replicas available). Reads should return the latest value (R=2, overlap with W=2). Kill two replicas — both reads and writes should fail (insufficient quorum).

**3. Never mix sloppy and strict quorums without understanding the gap.** If a write used a sloppy quorum (hinted to N5), a subsequent strict-quorum read of the designated N2/N3/N4 may not see the write until hinted handoff completes. This is a correctness hazard for financial or inventory systems.

**4. Run anti-entropy (repair) on a schedule.** In Cassandra, `nodetool repair` should run on a schedule shorter than your gc_grace_seconds (default 10 days). If a tombstone (delete marker) is not propagated to all replicas before gc_grace expires, the delete becomes invisible and deleted data resurfaces.

**5. Watch for CRDT merge explosion.** Vector-clock-based ORSets accumulate unbounded metadata if elements are frequently added and removed without compacting. Monitor CRDT metadata size; implement periodic compaction (AWS DynamoDB does this automatically for its native CRDT types).

---

## Checkpoint

**Q1.** With N=5, W=3, R=3, calculate the minimum number of replicas that must be healthy for reads AND writes to succeed simultaneously.

**A1.** Writes need W=3 of N=5 available. Reads need R=3 of N=5 available. The worst case is they need the same 3 replicas — so at minimum 3 healthy replicas suffice for both. Formally: the intersection requires W+R-N = 3+3-5 = 1 overlap node, meaning any set of 3 nodes includes at least 1 that participated in the write.

**Q2.** Explain why sloppy quorums break the W+R>N consistency guarantee.

**A2.** The W+R>N guarantee assumes writes go to the **designated** N replicas, so reads from R of those N replicas always overlap with at least W+R-N writes. With sloppy quorums, writes may land on nodes outside the designated set. A read from R designated nodes doesn't overlap with those sloppy-written nodes, so it may miss the write entirely.

**Q3.** What is a G-Counter CRDT and why can it only grow?

**A3.** A G-Counter assigns each node a slot in a vector. Only the owning node ever increments its slot. The global value is the sum of all slots. Merge takes the max of each slot. Because slots only increase and merge takes the max, the total value never decreases — it's grow-only. Supporting decrements would require a PN-Counter (positive/negative pair of G-Counters).

**Q4.** A Merkle tree comparison between two Cassandra replicas shows their root hashes differ, but after recursing two levels only the leftmost leaf subtree differs. What does this tell you about the divergence?

**A4.** The divergence is confined to a small key range (the leftmost leaf's key range). Specifically, O(log N) comparisons revealed that only 1 of N ranges differs. Anti-entropy only needs to sync that specific range, not the full dataset.

**Q5.** Under what circumstance does asynchronous replication lead to data loss, and how does semi-synchronous replication mitigate it?

**A5.** Data loss occurs when: (1) a write is acknowledged by the primary, (2) the primary crashes before the write is replicated to any secondary, (3) a secondary becomes the new primary — which does not have the write. Semi-synchronous replication mitigates this by requiring at least one secondary to acknowledge before the primary returns success. The surviving secondary has the write even if the primary crashes.

---

➡ Next: **Module 06 — Distributed Transactions** — when you need multiple nodes to agree on a multi-step operation or none of it.
