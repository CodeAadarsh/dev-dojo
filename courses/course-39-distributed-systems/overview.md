# Distributed Systems Fundamentals — Learning Path & Syllabus

> **Difficulty:** Advanced → Insane  
> **Estimated time:** 35-45 h  
> **Prerequisites:** course-10 (Backend Engineering), course-14 (System Design), Python 3.10+  
> **Topics:** distributed-systems, consensus, raft, paxos, cap-theorem, replication, clocks, gossip, transactions, streaming, exactly-once, fault-tolerance, architecture

---

## About This Course

The definitive distributed systems course for engineers targeting SDE-2 at Tier-1 companies. Ten deep modules covering the 8 Fallacies, logical clocks (Lamport, vector, HLC, Spanner TrueTime), CAP/PACELC with real system mappings, Paxos and Raft from first principles with traced failure scenarios, Dynamo-style quorums and anti-entropy, 2PC/Sagas/TCC/Percolator, SWIM gossip, LSM partitioning, Kafka/Flink exactly-once semantics, and debugging metastable production failures. Twelve hands-on challenges: implement vector clocks, build a 5-node Raft, implement Saga compensations, detect gossip convergence, survive a metastable load storm. The hardest course in the dojo.

---

## Modules

This course has **10 guided reading modules**. Work through them in order — each ends with a Checkpoint section to test your understanding before moving on.

### Module 01: The 8 Fallacies of Distributed Computing — and Why They Bite

On 21 October 2018 GitHub experienced a 24-hour incident after a 43-millisecond network disruption between its primary MySQL datacenter and its East Coast replica. What followed was a cascading replication lag, stale reads, and a split-brain scenario that required a complete manual failover. The root cause was not a bug in any single system — it was a set of assumptions engineers made about the network that turned out to be wrong. Those assumptions have a name: **the 8 Fallacies of Distributed Computing**, first documented by L Peter Deutsch and colleagues at Sun Microsystems in 1994.

### Module 02: Time, Clocks, and Ordering

In 2012 a time synchronization misconfiguration caused some AWS EC2 instances to have system clocks that drifted backward by several hours after an NTP resync. Applications using `System.currentTimeMillis()` for ordering events observed timestamps going backward — log entries appearing to precede the events that caused them, cache TTLs expiring instantly, and distributed locks releasing before their timeout. The lesson: **wall-clock time in a distributed system is not a reliable source of event ordering**.

### Module 03: The CAP and PACELC Theorems

In November 2020 Cloudflare published a post-mortem of a 27-minute outage affecting their authoritative DNS. The root cause: during a network partition event, their Raft-based KV store correctly prioritized consistency over availability — it refused to serve stale reads. Every DNS query that hit a partitioned node returned SERVFAIL instead of a potentially stale but functional answer. For end-users, this meant websites went down. For Cloudflare engineers, it was a deliberate tradeoff encoded into their system design. They had chosen CP. The question this module answers: **how do you choose, and what does "choosing" actually mean?**

### Module 04: Consensus: Paxos and Raft

In 2013 a bug in a distributed system at Jepsen-analyzed LinkedIn caused two nodes to both believe they were the leader of the same Raft group for a brief window — long enough for both to accept conflicting writes. The root cause was a subtle implementation error: the `requestVote` handler did not validate that the candidate's log was at least as up-to-date as the voter's. This violated Raft's Election Safety property. The incident illustrates the central challenge of consensus: the algorithm is simple to describe but trivially easy to implement incorrectly in ways that look correct under normal operation but fail catastrophically under partition + leader failure.

### Module 05: Replication and Quorums

The original DynamoDB paper (DeCandia et al., SOSP 2007) described a system designed around a simple insight: for Amazon's shopping cart use case, **always-writable** was more valuable than **always-consistent**. The design — leaderless replication with sloppy quorums and hinted handoff — became the blueprint for Cassandra, Riak, and an entire generation of "eventually consistent" databases. This module makes that design precise: the quorum math, its failure modes, the anti-entropy mechanisms that repair divergence, and when this model breaks.

### Module 06: Distributed Transactions

In 2019 a Stripe engineer published a post-mortem of a production incident where a payment flow partially succeeded: money was debited from the customer's account but not credited to the merchant's. The root cause was a classic 2PC coordinator crash — the coordinator committed the debit transaction but crashed before sending the commit command to the merchant service. Both services were technically ACID-compliant; the multi-service transaction was not. This module covers every mechanism for achieving atomicity across distributed systems: 2PC, 3PC, Sagas, TCC, and the production-proven designs used by Google Bigtable/TiDB (Percolator) and Google Spanner/Calvin.

### Module 07: Gossip, Failure Detectors, and Membership

When a Cassandra node crashes, the remaining nodes need to know about it within seconds — not to block their operations, but to route requests away from the dead node and begin repair. The mechanism Cassandra uses is **gossip** combined with the **phi-accrual failure detector** — the same design used by Akka, HashiCorp's Consul/Serf, and Amazon's S3 ring. It's a masterclass in trading false certainty (binary heartbeats) for calibrated confidence (suspicion probability).

### Module 08: Distributed Storage and Partitioning

When Discord announced they'd migrated from Cassandra to ScyllaDB in 2023 and then began migrating to a custom FoundationDB-backed system, the core problem they cited was partition hot spots: a small number of Discord channels with extremely high message throughput caused single Cassandra partitions to receive disproportionate write load. The partition key (channel_id) was well-chosen for read access patterns but terrible for write distribution. Understanding **why** requires a thorough understanding of consistent hashing, range partitioning, virtual nodes, and hot-spot handling — the content of this module.

### Module 09: Streaming and Exactly-Once Semantics

In 2017 Uber published a detailed post-mortem about their "Surge pricing was double-applied" incident. The root cause: a Kafka consumer crashed after processing a fare event but before committing the offset. On restart, it reprocessed the event — and the surge calculation was not idempotent, so the same event was counted twice, inflating surge prices for a window of ~20 minutes. The fix wasn't just committing offsets earlier — it required rethinking the entire processing pipeline's delivery guarantee. This module explains what "exactly-once" actually means, how Kafka transactions achieve it, how Flink's Chandy-Lamport checkpoints provide exactly-once state, and the fundamental tension between performance and delivery guarantees.

### Module 10: Debugging Production Distributed Systems

On December 7, 2021, AWS experienced a catastrophic outage in us-east-1 that lasted most of the working day. The proximate cause was a network configuration change that overwhelmed internal DNS resolvers. But the incident post-mortem identified a deeper pattern: **metastability** — the system had been in a subtly degraded state for hours before the visible outage, with internal retry storms and slow DNS responses that individually looked benign but collectively pushed the system into a phase transition. By the time engineers noticed, the system was in a runaway feedback loop that standard remediation couldn't break without a full restart of key services.

---

## Challenges

This course has **12 hands-on challenges**. Each challenge plants a scenario in your terminal; you investigate and capture the flag.

| # | Challenge | Difficulty | Type | Est. | Points |
|---|-----------|-----------|------|------|--------|
| 1 | Vector Clocks: Merge Concurrent Updates | Medium | verifier | 45 min | 30 pts |
| 2 | Raft: Leader Election | Hard | verifier | 90 min | 50 pts |
| 3 | Raft: Log Replication and Log Matching | Hard | verifier | 120 min | 60 pts |
| 4 | CAP / PACELC: Pick Your Poison | Medium | discovery | 30 min | 25 pts |
| 5 | Consistent Hash Ring with Virtual Nodes | Medium | verifier | 45 min | 30 pts |
| 6 | Hybrid Logical Clock: Causality Under Drift | Hard | verifier | 75 min | 50 pts |
| 7 | Saga Choreography: 4-Step Booking with Compensations | Hard | verifier | 90 min | 55 pts |
| 8 | Gossip Convergence: SWIM-Style Failure Detection | Medium | verifier | 60 min | 35 pts |
| 9 | Idempotency Keys: Exactly-One Side Effect | Medium | verifier | 45 min | 30 pts |
| 10 | Two Generals: Solvable vs Fundamentally Impossible | Easy | discovery | 20 min | 15 pts |
| 11 | Metastable Recovery: Load Shedding Under Thundering Herd | Insane | verifier | 150 min | 100 pts |
| 12 | Production Post-Mortem: Cascading Failure Analysis | Hard | discovery | 45 min | 40 pts |

### Challenge Objectives

**1. Vector Clocks: Merge Concurrent Updates:** Implement a correct vector clock with merge, comparison, and concurrent-write reconciliation so a Dynamo-style KV store produces consistent replicas.
**2. Raft: Leader Election:** Implement RequestVote and election timeout in a 5-node Raft skeleton; your implementation must elect exactly one leader in the presence of randomized partition schedules.
**3. Raft: Log Replication and Log Matching:** Build on the leader election skeleton: implement AppendEntries with the log matching property; replicate entries to a quorum and verify no committed entry is ever lost across leader changes.
**4. CAP / PACELC: Pick Your Poison:** Given three real system descriptions, correctly classify each on the CAP and PACELC grids, then answer 5 scenario questions about consistency tradeoffs.
**5. Consistent Hash Ring with Virtual Nodes:** Implement a consistent hash ring with virtual nodes; demonstrate O(1/N) key movement when adding/removing nodes and < 10% load imbalance across nodes.
**6. Hybrid Logical Clock: Causality Under Drift:** Implement a Hybrid Logical Clock that correctly tracks causality through send/receive events even when physical clocks have deliberate 500ms drift between nodes.
**7. Saga Choreography: 4-Step Booking with Compensations:** Build a 4-step booking saga (hotel, flight, car, payment) with correct compensations; every failure scenario must leave the system in a consistent state with no phantom reservations.
**8. Gossip Convergence: SWIM-Style Failure Detection:** Implement a push-pull gossip protocol that detects node failures and converges state to all live nodes within ceil(log2(N)) + 2 rounds for N up to 64 nodes.
**9. Idempotency Keys: Exactly-One Side Effect:** Build an idempotent payment endpoint backed by an in-memory store; a stress test that replays the same request 1000 times must produce exactly one debit side-effect.
**10. Two Generals: Solvable vs Fundamentally Impossible:** Given 5 coordination scenarios, correctly classify each as solvable with standard distributed protocols or fundamentally impossible due to the Two Generals problem.
**11. Metastable Recovery: Load Shedding Under Thundering Herd:** Implement load shedding and exponential backoff with jitter in a simulated overloaded service; break a thundering herd retry storm and restore 95% throughput within 30 simulated seconds.
**12. Production Post-Mortem: Cascading Failure Analysis:** Read a fictional post-mortem of a 4-service cascade failure; identify the root cause, three contributing factors, and two architectural changes that would prevent recurrence.

---

## Suggested Learning Order

```
Module 1: The 8 Fallacies of Distributed Computing — and Why They Bite
  ↓
Module 2: Time, Clocks, and Ordering
  ↓
Module 3: The CAP and PACELC Theorems
  ↓
Module 4: Consensus: Paxos and Raft
  ↓
Module 5: Replication and Quorums
  ↓
Module 6: Distributed Transactions
  ↓
Module 7: Gossip, Failure Detectors, and Membership
  ↓
Module 8: Distributed Storage and Partitioning
  ↓
Module 9: Streaming and Exactly-Once Semantics
  ↓
Module 10: Debugging Production Distributed Systems
  ↓
Challenge 1: Vector Clocks: Merge Concurrent Updates
  ↓
Challenge 2: Raft: Leader Election
  ↓
Challenge 3: Raft: Log Replication and Log Matching
  ↓
Challenge 4: CAP / PACELC: Pick Your Poison
  ↓
Challenge 5: Consistent Hash Ring with Virtual Nodes
  ↓
Challenge 6: Hybrid Logical Clock: Causality Under Drift
  ↓
Challenge 7: Saga Choreography: 4-Step Booking with Compensations
  ↓
Challenge 8: Gossip Convergence: SWIM-Style Failure Detection
  ↓
Challenge 9: Idempotency Keys: Exactly-One Side Effect
  ↓
Challenge 10: Two Generals: Solvable vs Fundamentally Impossible
  ↓
Challenge 11: Metastable Recovery: Load Shedding Under Thundering Herd
  ↓
Challenge 12: Production Post-Mortem: Cascading Failure Analysis
```

> **Track your progress** using the platform — solved challenges show a checkmark on the course page, and each module page shows "Module X of Y" so you always know where you are.
