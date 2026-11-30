# The CAP and PACELC Theorems

In November 2020 Cloudflare published a post-mortem of a 27-minute outage affecting their authoritative DNS. The root cause: during a network partition event, their Raft-based KV store correctly prioritized consistency over availability — it refused to serve stale reads. Every DNS query that hit a partitioned node returned SERVFAIL instead of a potentially stale but functional answer. For end-users, this meant websites went down. For Cloudflare engineers, it was a deliberate tradeoff encoded into their system design. They had chosen CP. The question this module answers: **how do you choose, and what does "choosing" actually mean?**

---

## 1. CAP Theorem: The Correct Statement

Eric Brewer's 2000 keynote conjecture (formalized by Gilbert and Lynch in 2002) states:

> A distributed data store cannot simultaneously provide all three of:
> - **Consistency (C)**: every read receives the most recent write or an error
> - **Availability (A)**: every request receives a (non-error) response, though possibly stale
> - **Partition tolerance (P)**: the system continues operating despite network partitions

The theorem is widely misunderstood. Here are the common misreadings:

**Misreading 1: "Pick any two of three."**
Partition tolerance is not optional in a real network. Networks do partition. Any system deployed on more than one machine **must** handle partitions. The real choice is: **during a partition, do you choose consistency or availability?**

**Misreading 2: "CAP covers all tradeoffs."**
CAP only applies during a network partition. It says nothing about the latency-consistency tradeoff during normal operation (that's PACELC, covered below).

**Misreading 3: "Consistency in CAP = ACID consistency."**
In CAP, C means **linearizability** (every read sees the latest write). ACID consistency is about data invariants (referential integrity, etc.) — an entirely different concept.

### Visualizing the Choice During a Partition

```
         Normal operation:
         C1 ──── request ──── C1
         C2 ──── request ──── C2
         C1 ←──── sync ─────► C2   (all good, both copies up-to-date)

         During partition:
         C1 ─ ─ ─ ─ ─ ─ ─ ─ C2   (partition: C1 and C2 cannot communicate)
              ↑
         Write arrives at C1

         Choice A (CP — favor consistency):
           C1 rejects reads that require C2 confirmation → error response
           C2 rejects writes → error response
           Both nodes are consistent with each other: they don't serve stale data
           BUT: some requests fail (not "available" in CAP terms)

         Choice B (AP — favor availability):
           C1 accepts write, serves reads from its own copy
           C2 serves reads from its own (stale) copy
           Both nodes respond: availability preserved
           BUT: C1 and C2 diverge → consistency violated
```

---

## 2. The Consistency Spectrum

CAP's C is binary in theory but a spectrum in practice. From strongest to weakest:

### Linearizability (External Consistency)

Every operation appears to take effect atomically at some point between its invocation and its response. Reads always see the latest committed write. The system behaves as a single-node register.

**Examples**: Google Spanner, etcd (linearizable reads), Zookeeper (linearizable writes).

**Cost**: Requires quorum reads and/or leader-only reads. Cross-datacenter linearizability requires commit wait (Spanner) or cross-region Paxos.

### Sequential Consistency

All operations from all processes appear to execute in some sequential order that is consistent with the per-process order. Unlike linearizability, this order does not have to match real-world time.

**Example**: Original Lamport definition. Some relaxed memory models in CPUs (x86 TSO is sequentially consistent for some access patterns).

### Causal Consistency

If operation A causally precedes operation B (A happened-before B), then all nodes that observe B also observed A first. Concurrent operations can be observed in any order.

**Examples**: MongoDB (causally consistent sessions), Cassandra (lightweight transactions approximate this), Cosmos DB (bounded staleness).

### Read-Your-Writes (Session Consistency)

A client always sees the effects of its own writes. Other clients may see stale data.

**Common implementation**: Write to the primary; route that client's subsequent reads to the primary (or a replica that has caught up to the write timestamp). Used in almost every web application.

### Monotonic Reads

If a client observes value V at time T, all subsequent reads return V or a value more recent than V. A client never sees data go backward in time.

### Eventual Consistency

If no new updates are made to an object, eventually all replicas will converge to the same value. No bounds on "eventually." The weakest meaningful guarantee.

**Examples**: DynamoDB (default), Cassandra (default), DNS.

```
Consistency Spectrum (strongest → weakest)
══════════════════════════════════════════
Linearizable   ← Spanner, etcd, ZooKeeper
Sequential     ← Some relaxed CPU models
Causal         ← MongoDB sessions, Cosmos
Read-Your-Writes← Most web apps
Monotonic Reads ← Many eventual-consistent stores
Eventual       ← DynamoDB default, Cassandra default, DNS
══════════════════════════════════════════
```

---

## 3. PACELC: The Complete Tradeoff

Daniel Abadi published PACELC in 2012 to address what CAP ignores: the latency-consistency tradeoff during **normal operation** (no partition).

> **PAC**: if there is a **P**artition, the system must choose between **A**vailability and **C**onsistency.
> **ELC**: **E**lse (during normal operation), the system must choose between **L**atency and **C**onsistency.

```
System State:
  Partition?  ──► YES → PAC: choose Availability or Consistency
  No partition? ──► ELC: choose Latency or Consistency
```

The ELC tradeoff is subtle but critical. To guarantee linearizability during normal operation, every write must be acknowledged by a quorum of replicas before returning. This adds 1–2 RTTs of latency per write. A system that prioritizes latency may acknowledge the write as soon as the primary commits it (before replica acknowledgement), sacrificing linearizability for lower tail latency.

---

## 4. System Mapping: Real Systems on the PACELC Grid

```
                         Partition:  Availability      Consistency
                         ───────────────────────────────────────────
                              AP   │  DynamoDB, Cassandra, CouchDB
                              CP   │  HBase, BigTable, etcd, ZooKeeper, MongoDB primary

                         Else (normal):  Latency        Consistency
                         ────────────────────────────────────────────
                              EL   │  DynamoDB, Cassandra
                              EC   │  VoltDB, Spanner, etcd
```

### etcd (Used by Kubernetes)

- **Partition behavior**: CP — a minority partition stops accepting writes (Raft ensures only the majority can commit)
- **Normal operation**: EC — all reads and writes go through the Raft leader, which contacts a quorum before returning. This adds ~1–2ms per operation on a 3-node cluster in the same datacenter.
- **Why CP for Kubernetes?** The etcd cluster stores cluster state (pod specs, service accounts, secrets). Serving stale data would cause the scheduler to make decisions based on outdated state — e.g., scheduling a pod to a node that is actually full.

### DynamoDB

- **Partition behavior**: AP — DynamoDB continues accepting reads and writes even during a partition, potentially serving stale data
- **Normal operation**: EL — Eventually consistent reads return immediately from any replica (1 RTT). Strongly consistent reads require reading from the primary (1 RTT but higher latency). DynamoDB by default uses eventual consistency.
- **Why AP?** DynamoDB is designed for high-throughput internet workloads (shopping carts, session stores) where availability matters more than strict consistency. Users can tolerate seeing a slightly stale cart.

### Cassandra

- **Partition behavior**: AP — Cassandra will accept writes to any node in the ring; ALL writes are accepted even if some replicas are down
- **Normal operation**: EL with tunable consistency — `QUORUM` reads/writes give causal consistency; `ONE` gives eventual consistency; `ALL` gives strong consistency but high latency
- **Consistency math**: With N=3 replicas, W (write quorum) + R (read quorum) > N means every read sees at least one node with the latest write.
  - `W=2, R=2`: 2+2=4 > 3 → consistent reads
  - `W=1, R=1`: 1+1=2 ≤ 3 → may read stale

### Google Spanner

- **Partition behavior**: CP — Spanner uses Paxos groups; a majority partition stops writes
- **Normal operation**: EC — TrueTime commit wait adds 2–14ms but ensures external consistency globally. Read-only transactions are served at a timestamp in the past (no locking needed) and are very fast.
- **Why not EL?** Spanner's target use case (Google Finance, Google Ads) requires financial correctness — serving stale balances is not acceptable.

### MongoDB

- **Partition behavior**: CP — a MongoDB replica set without a primary stops accepting writes
- **Normal operation (pre-4.0 default)**: EL — reads from secondaries may be stale
- **Normal operation (w:majority, j:true)**: EC — write is acknowledged only after majority of replica set commits it to the oplog

---

## 5. Consistency Anomalies: What Goes Wrong

### Stale Read

```
Client A writes X=5 to primary
Client B reads X from replica → gets X=4 (replica not yet synced)
```

Causes: reporting dashboards showing "yesterday's numbers," cache entries not invalidated, read replicas returning stale account balances.

### Lost Update (Concurrent Writes)

```
Client A reads X=5, computes X+1=6, writes X=6
Client B reads X=5, computes X+1=6, writes X=6
Expected: X=7 (two increments)
Actual: X=6 (one increment lost)
```

Fix: atomic compare-and-swap (CAS), transactions, or CRDT-based counters.

### Write Skew

```
Transaction A: reads count_a=1, count_b=1, checks count_a+count_b >= 2 (true), sets count_a=0
Transaction B: reads count_a=1, count_b=1, checks count_a+count_b >= 2 (true), sets count_b=0
Result: count_a=0, count_b=0, invariant violated
```

Write skew can't be prevented with row-level locks alone — it requires serializable isolation or predicate locks.

---

## Debugging

**1. Know your database's default consistency level.** DynamoDB and Cassandra default to eventual consistency. If you need read-your-writes, you must explicitly request strongly consistent reads or use the correct quorum settings.

**2. Test with network partitions.** Use Toxiproxy to simulate a partition between your application and its primary DB. Does the application serve errors, stale data, or hang? The answer should be a deliberate choice, not a surprise.

**3. Understand your replica lag SLA.** For eventually consistent systems, measure replication lag at P99 (not average). A "1-second average lag" with P99=30s means 1% of users see 30-second-old data.

**4. Watch for read-your-writes violations in multi-region setups.** If a user writes to us-east-1 but their next request is routed to eu-west-1, they may not read their own write. Solve with session consistency (route same user to same region) or use a primary-read window after writes.

**5. When debugging "data appears to disappear" bugs, check consistency levels.** The most common cause is an eventually consistent read returning a pre-write snapshot. Increasing the read consistency level (at the cost of latency) often immediately resolves the bug.

---

## Checkpoint

**Q1.** Why is "pick any two of CAP" a misleading framing?

**A1.** Partition tolerance is not optional — networks partition. So the real choice is only between consistency and availability **during** a partition. During normal operation, you can have both C and A; the tradeoff is between latency and consistency (PACELC ELC).

**Q2.** A Cassandra cluster has N=5, W=3, R=3. Is this consistent? What is the overlap?

**A2.** W+R = 6 > N=5. The overlap is W+R-N = 1 node guaranteed to have the latest write visible to any read. This configuration provides read-after-write consistency.

**Q3.** etcd uses Raft and is classified CP. What happens to a Kubernetes cluster when the etcd quorum is lost (more than half the nodes fail)?

**A3.** The cluster control plane becomes read-only (no new pods can be scheduled, no config changes accepted). Existing workloads continue running (the data plane is not affected), but no new scheduling decisions are made until quorum is restored.

**Q4.** What is the difference between linearizability and causal consistency? Give a concrete example where they differ.

**A4.** Linearizability requires every read to see the latest write globally. Causal consistency only requires that causally related operations are ordered correctly. Example: User A posts a comment, then posts a reply. Under causal consistency, any user who sees the reply also sees the original comment. Under linearizability, any user reading at any time sees the most recent state of both. If User B sees the reply but not the original comment, causal consistency is violated. Linearizability adds the requirement that there's a single global timeline — something causal consistency doesn't require.

**Q5.** DynamoDB is AP/EL. What does this mean for a shopping cart application?

**A5.** During a partition: the cart continues accepting writes (adds/removes items) even if some nodes can't communicate. After partition heals, conflicting versions are reconciled (DynamoDB uses last-write-wins by default). During normal operation: cart reads return quickly (EL = low latency priority over consistency), but may briefly show a stale view. This tradeoff is acceptable for shopping carts — users can tolerate briefly seeing an item they just removed.

**Q6.** What is write skew, and why is row-level locking insufficient to prevent it?

**A6.** Write skew occurs when two transactions each read a set of rows, check a condition, and each make a write that is valid given the reads, but together they violate the invariant. Row-level locking is insufficient because each transaction locks only the rows it writes, not the rows it reads. If neither transaction writes the same row, they don't block each other — but their combined effect violates the invariant. Prevention requires serializable isolation or explicit predicate/range locks.

---

➡ Next: **Module 04 — Consensus: Paxos and Raft** — the foundation that makes CP systems work.
