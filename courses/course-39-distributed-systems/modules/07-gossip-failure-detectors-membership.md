# Gossip, Failure Detectors, and Membership

When a Cassandra node crashes, the remaining nodes need to know about it within seconds — not to block their operations, but to route requests away from the dead node and begin repair. The mechanism Cassandra uses is **gossip** combined with the **phi-accrual failure detector** — the same design used by Akka, HashiCorp's Consul/Serf, and Amazon's S3 ring. It's a masterclass in trading false certainty (binary heartbeats) for calibrated confidence (suspicion probability).

This module covers SWIM (the foundational protocol), gossip convergence math, phi-accrual, and epidemic broadcast — the primitives behind virtually every large-scale cluster membership system.

---

## 1. The Failure Detection Problem

A **failure detector** in a distributed system answers the question: "is node X currently up?"

The formal impossibility (Chandra-Toueg, 1996): in an asynchronous network, a perfect failure detector (never makes mistakes, never misses failures) is impossible. You can build a **complete** detector (eventually detects all failures) or an **accurate** one (never suspects a live node), but not both simultaneously in a fully asynchronous model.

### Practical Failure Detectors

The pragmatic approach: use **timeouts** with configurable sensitivity. The tradeoffs:

```
Short timeout:  Fast failure detection, high false positive rate
                (live nodes falsely suspected → unnecessary failovers)

Long timeout:   Slow failure detection, low false positive rate
                (but dead nodes hold locks for a long time)
```

Practical systems make this **adaptive**: rather than a fixed timeout, they model the distribution of heartbeat arrival times and derive a suspicion probability that grows as a heartbeat is increasingly overdue.

---

## 2. SWIM: Scalable Weakly-consistent Infection-style Membership

SWIM (Das et al., 2002) is the protocol behind Consul/Serf, Hashicorp's distributed systems, and the gossip layer in many cloud-native systems.

### Direct Ping

Each node periodically sends a `ping` to a randomly selected target. If the target responds with an `ack` within the timeout, it's alive. If not, escalate:

```
Node A                 Node B
  │                     │
  │── ping ────────────►│
  │                     │
  │◄── ack ─────────────│   (happy path: B is alive)
```

### Indirect Ping (k-subgroup probe)

If the direct `ack` doesn't arrive within timeout, Node A does not immediately suspect B. Instead, it sends `ping-req(B)` to k randomly-chosen nodes (default k=3):

```
Node A      Node C      Node D      Node E      Node B
  │                                              │
  │─── ping-req(B) ─────────────────►            │
  │─── ping-req(B) ────────────►                 │
  │─── ping-req(B) ──────────────►               │
  │                                              │
  │          ┌──── C pings B ──────────────────►│
  │          │                                   │
  │          │◄─── B acks C ─────────────────────│
  │◄─────────┘ C sends ack to A  
```

If none of the k proxy nodes receives an ack from B within the extended timeout, A **suspects** B.

### Suspicion Mechanism

A suspected node is marked as `Suspect` (not `Dead`). The suspect state is gossipped. If B is alive, it hears the suspicion and broadcasts an `Alive` message refuting it. If B doesn't refute within a configured window, it transitions to `Confirmed Dead`.

```
State Machine:
  Alive ──────────────────────────────────────────► Dead
    │                     ▲
    │   indirect probe     │ refutes suspicion
    │   fails              │
    └────────────── Suspect
```

### Why SWIM Scales

Heartbeat-based protocols (each node sends heartbeats to all other nodes) have O(N²) message complexity. SWIM's ping-based approach uses O(N) messages per detection cycle. The indirect ping adds k×O(1) messages per failure detection, still O(N) total.

---

## 3. Gossip Protocols

Gossip (epidemic broadcast, rumor-spreading) disseminates information through the cluster by having each node periodically infect a random set of k neighbors with the information it knows.

### Push Gossip

```
Round 0: Node A has news "X=5"
Round 1: A gossips to random {B, C, D}: {B, C, D} now know X=5
Round 2: B gossips to {E, F, G}; C gossips to {H, A, I}; D gossips to {J, K, A}
         Additional nodes learn: {E,F,G,H,I,J,K}
...
```

### Push-Pull Gossip

More efficient: when Node A gossips to B, B responds with what it knows that A doesn't. This halves convergence time.

### Convergence Rate

With N nodes and fanout f (each node gossips to f random peers per round):

After k rounds, the expected number of **uninfected** nodes is:

```
E[uninfected(k)] = N × (1 - f/N)^k ≈ N × e^(-f×k/N)
```

Solving for k to reach ~1 uninfected node:

```
N × e^(-f×k/N) ≈ 1
e^(-f×k/N) ≈ 1/N
-f×k/N = -ln(N)
k = N × ln(N) / f
  = O(N log N / f)
```

With constant fanout f (e.g., f=3), convergence takes **O(log N) rounds**. With round duration d milliseconds, convergence time ≈ d × ln(N) / f.

**Example**: 1000-node cluster, f=3, d=200ms:
```
k = 1000 × ln(1000) / 3 ≈ 1000 × 6.9 / 3 ≈ 2300 rounds
Wait — this is wrong. Let me recalculate:

Actually for epidemic gossip with fanout f per node:
  After k rounds: fraction infected = 1 - e^(-f*k)
  With N=1000, f=3: reaches 99% infection at k = -ln(0.01)/3 ≈ 1.5 rounds

Practically for k rounds of gossip where each already-infected node gossips:
  Rounds to full convergence ≈ log_f(N) = log_3(1000) ≈ 6.3 rounds ≈ 7 rounds

At 200ms per round: convergence ≈ 1.4 seconds for 1000 nodes
```

This O(log N) convergence is why gossip scales to thousands of nodes where broadcast (O(N) messages) would saturate the network.

---

## 4. Phi-Accrual Failure Detector

Developed by Hayashibara et al. (2004) and used by Cassandra and Akka, the phi-accrual detector produces a **continuous suspicion level** (φ) rather than a binary "alive/dead":

```
φ(t) = -log₁₀( P(T_now - T_last_heartbeat) )

Where P is the probability of a heartbeat interarrival time exceeding the current gap.
```

The distribution of heartbeat interarrival times is modeled as a Gaussian (normal distribution) with mean µ and standard deviation σ, estimated from a sliding window of recent heartbeat timestamps.

```
Recent heartbeat arrivals (ms): [100, 103, 98, 102, 101, 99, 104]
µ = mean ≈ 101ms
σ = std dev ≈ 2ms

If current gap = 105ms:
  z = (105 - 101) / 2 = 2.0
  P(gap > 105ms) = 1 - Φ(z) ≈ 0.023 (CDF of normal distribution)
  φ = -log₁₀(0.023) ≈ 1.6

If current gap = 115ms:
  z = (115 - 101) / 2 = 7.0
  P(gap > 115ms) ≈ 1.3×10⁻¹²
  φ = -log₁₀(1.3×10⁻¹²) ≈ 11.9
```

A higher φ means greater suspicion. Applications choose a threshold (Cassandra default: φ=8 → ~99.9999% probability the node is dead).

```
φ < 1:   "Barely late, probably just a GC pause"
φ = 4:   "1 in 10,000 chance this is a live node"
φ = 8:   "1 in 10^8 chance — declare dead"
φ = 16:  "Absolutely certain"
```

This adaptive approach means the detector automatically adjusts to network jitter: if your network is noisy (high σ), the threshold naturally requires more staleness before declaring a node dead, reducing false positives.

---

## 5. Cluster Membership: The Full Picture

Combining gossip + phi-accrual gives a complete membership protocol:

```
Cluster state dissemination:

Node A            Node B            Node C            Node D
  │                 │                 │                 │
  │ Every interval T:                                   │
  │                 │                 │                 │
  ├── gossip ──────►│                 │                 │
  │  {membership:   │                 │                 │
  │   A:alive v5,   │                 │                 │
  │   B:alive v3,   │                 │                 │
  │   C:alive v7}   │                 │                 │
  │                 │                 │                 │
  │                 ├── gossip ───────►                 │
  │                 │  {membership:   │                 │
  │                 │   A:alive v5,   │                 │
  │                 │   B:alive v3+1, │                 │
  │                 │   C:alive v7}   │                 │

                    C crashes

  Node D detects C is overdue (φ > 8):
  D marks C as Suspect(C), gossips {C:Suspect v8}

  All nodes receive Suspect(C), wait for C to refute...
  Timeout expires, C does not refute:
  D transitions C to Dead, gossips {C:Dead v9}
```

### Incarnation Numbers

Each node maintains an **incarnation number** that it increments when it refutes a suspicion. Gossip messages include `{nodeId, state, incarnationNumber}`. A node only updates its view of another node if the incoming message has a higher incarnation number.

This prevents stale "Dead" messages from overriding newer "Alive" messages.

---

## 6. Epidemic Broadcast: Beyond Membership

The same gossip mechanism that propagates membership information is used for distributing any cluster-wide information:

- **Cassandra**: schema changes, token ring topology
- **Consul**: health check state, service catalog
- **CockroachDB**: range lease information
- **Kubernetes (future designs)**: watch events at scale

The key property: **best-effort eventual delivery**. Gossip does not guarantee that every node receives every message. It guarantees convergence: *eventually* every live node will receive the information, with probability 1 as rounds → ∞.

For **reliable epidemic broadcast** (every live node is guaranteed to eventually deliver every message), you add an acknowledgement mechanism: a node continues gossipping a message until it has received confirmation from all nodes (or uses a probabilistic termination condition).

---

## Debugging

**1. Monitor SWIM gossip message counts.** Under normal operation, gossip traffic is O(N) per second. If you see O(N²) traffic, a misconfiguration is causing direct broadcast (not gossip). Cassandra exposes `org.apache.cassandra.gms:type=Gossiper:AllEndpointStates` via JMX.

**2. Tune phi threshold for your environment.** The default φ=8 in Cassandra is calibrated for datacenter latencies. If you run across regions (higher jitter, higher σ), the threshold should be higher (e.g., φ=12) to prevent false positives during cross-region latency spikes.

**3. Watch for gossip convergence delays.** If a node crash takes >30 seconds to propagate to all nodes, check fanout (f), gossip interval, and whether gossip is being rate-limited. Convergence time ≈ gossip_interval × log_f(N).

**4. Implement suspicion + refutation for self-detects.** A healthy node that gets falsely suspected due to a GC pause must be able to broadcast a high-incarnation "Alive" message to refute the suspicion. Without this, GC-induced pauses can cause false evictions.

**5. Check for "zombie" nodes in Cassandra's gossip state.** Run `nodetool gossipinfo` and look for nodes that show up as Dead or Left but are not being removed. These are gossip "vampires" — stale state that never expires. Clear them with `nodetool removenode` or `nodetool assassinate`.

---

## Checkpoint

**Q1.** Why does SWIM use an indirect ping (ping-req) before declaring a node suspect, rather than immediately declaring it suspect after a direct ping timeout?

**A1.** The direct ping may fail due to a transient network issue between specifically A and B, even though B is healthy and reachable from other nodes. The indirect ping asks k other nodes to probe B — if none can reach B, it's much more likely that B is actually dead rather than just the A→B path being temporarily disrupted.

**Q2.** A 500-node cluster uses gossip with fanout f=3 and gossip interval 200ms. Approximately how long does it take for news of a node failure to reach all nodes?

**A2.** Convergence rounds ≈ log₃(500) = ln(500)/ln(3) ≈ 6.21/1.1 ≈ 5.65 ≈ 6 rounds. Time = 6 × 200ms = 1.2 seconds. In practice, a few additional rounds are needed to ensure the last few nodes are reached, so ~2 seconds is a reasonable estimate.

**Q3.** What is the phi-accrual failure detector's key advantage over a fixed-timeout failure detector?

**A3.** A fixed-timeout detector has a fixed false positive rate regardless of network conditions — a GC pause or network jitter spike causes false positives. Phi-accrual adapts: it models the heartbeat interarrival distribution from a sliding window. Under high jitter (high σ), the phi value grows more slowly, requiring a longer gap before triggering suspicion. Under stable conditions (low σ), it triggers faster. This self-calibration reduces false positives without requiring manual timeout tuning.

**Q4.** What is an incarnation number in SWIM gossip, and why is it needed?

**A4.** An incarnation number is a per-node monotonic counter that a node increments when it needs to refute a suspicion. Gossip messages include `{nodeId, state, incarnationNumber}`. Nodes only accept updates with a higher incarnation number than what they've seen. This prevents stale "Dead" messages (with low incarnation) from overwriting newer "Alive" messages (with high incarnation) when gossip delivers messages out of order.

**Q5.** How does epidemic gossip's O(log N) convergence compare to broadcast-based membership protocols, and why does this matter at 10,000+ nodes?

**A5.** Broadcast sends a message to all N nodes directly: O(N) messages per propagation. Gossip sends to f random peers per round, achieving O(log N) rounds at O(f × log N) messages total. At 10,000 nodes, broadcast generates 10,000 messages per event; gossip generates ~f × 13 ≈ 39 messages. More importantly, broadcast creates a fan-in at any single source (the broadcasting node must handle N outbound connections simultaneously), which saturates network and CPU. Gossip distributes this load uniformly across all nodes.

---

➡ Next: **Module 08 — Distributed Storage and Partitioning** — how data is split, located, and rebalanced across a cluster.
