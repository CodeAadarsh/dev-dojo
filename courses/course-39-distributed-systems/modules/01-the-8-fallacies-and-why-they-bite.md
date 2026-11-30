# The 8 Fallacies of Distributed Computing — and Why They Bite

On 21 October 2018 GitHub experienced a 24-hour incident after a 43-millisecond network disruption between its primary MySQL datacenter and its East Coast replica. What followed was a cascading replication lag, stale reads, and a split-brain scenario that required a complete manual failover. The root cause was not a bug in any single system — it was a set of assumptions engineers made about the network that turned out to be wrong. Those assumptions have a name: **the 8 Fallacies of Distributed Computing**, first documented by L Peter Deutsch and colleagues at Sun Microsystems in 1994.

This module makes those fallacies concrete. For each one we show the assumption, the reality, the latency numbers that quantify the gap, and an incident where engineers learned the hard way.

---

## 1. "The Network Is Reliable"

### The Assumption

Engineers often write code that makes a network call and assumes it succeeds. If the call fails, they handle the exception. What they don't handle is **partial failure**: the network silently drops the request, the response, or arbitrarily truncates a stream after some bytes.

### The Reality

In a modern cloud datacenter, any given TCP connection experiences:
- Packet loss: typically 0.001–0.1%, spiking during congestion events
- Silent drops at firewalls, load balancers, or congestion-controlled switches
- Split-brain scenarios where both sides believe the other has failed but neither is correct
- Asymmetric failures: writes succeed on the receiver but the ACK never reaches the sender

The hardest failures are **not** errors — they are **timeouts**. A timeout is ambiguous: did the server receive and execute the request? Did it not receive it? Did it receive it, start executing, then die? You cannot know.

### Latency Numbers (Commit to Memory)

```
Operation                            Approximate Latency
─────────────────────────────────────────────────────────
L1 cache reference                   0.5   ns
Branch misprediction                 5     ns
L2 cache reference                   7     ns
Mutex lock/unlock                    25    ns
Main memory reference (DRAM)         100   ns
Compress 1K bytes with Snappy        3     µs
Send 1KB over 1Gbps LAN              10    µs
SSD random read (NVMe)               100   µs
Read 1MB sequentially from SSD       1     ms
Round-trip within same datacenter    0.5   ms
HDD random read (spindle)            10    ms
Read 1MB sequentially from HDD       20    ms
Round-trip US West → US East         40    ms
Round-trip US → Europe               80    ms
Round-trip US → India                200   ms
DNS lookup (uncached)                20–80 ms
TCP connection setup (US→EU)         150   ms
─────────────────────────────────────────────
```

**Key insight**: a cross-datacenter round trip is 100,000× slower than a cache hit. Any distributed algorithm that requires multiple RTTs in the critical path will dominate latency.

### Cloudflare Incident (July 2019)

Cloudflare pushed a bad WAF regex (`.*(?:.*=.*)` with catastrophic backtracking) that consumed 100% CPU on every PoP globally within 27 minutes. All HTTP traffic was affected because every request went through the WAF. The fix was a rollback, but rolling back itself took time because the rollback had to propagate across a distributed system. The fallacy: they assumed their "reliable" deployment pipeline would catch this — it didn't, because the pipeline and the WAF ran in the same process.

---

## 2. "Latency Is Zero"

### The Assumption

Calling a function in another service feels like calling a local function. The API is the same. The ergonomics are the same. Developers write `user = userService.getUser(id)` as if it's a local call.

### The Reality

It isn't. That call traverses:
1. Your process's TCP stack → kernel
2. Network interface card
3. Physical or virtual network fabric
4. The remote NIC
5. The remote kernel's TCP stack
6. The remote process

The minimum floor is ~0.1ms within a datacenter, 40–200ms cross-region. At P99 (99th percentile), the same call can be 10–50× higher due to GC pauses, kernel scheduling jitter, and queue buildup.

### Tail Latency Amplification

```
         Service A ──┬── calls B  (P50: 1ms, P99: 50ms)
                     ├── calls C  (P50: 1ms, P99: 50ms)
                     └── calls D  (P50: 1ms, P99: 50ms)

P(all 3 complete in < 50ms) = P(B<50ms) × P(C<50ms) × P(D<50ms)
                             = 0.99 × 0.99 × 0.99
                             = 0.97

So 3% of requests to A experience > 50ms even though only 1% of individual calls do.
```

As the fan-out increases, tail latency dominates. A service with 10 downstream calls each at P99=50ms sees P99 as the **maximum** of 10 independent random variables — not the average.

---

## 3. "Bandwidth Is Infinite"

### The Assumption

You can send as much data as you want between services. Serializing entire objects, returning full rows from every query, sending uncompressed logs.

### The Reality

Network interfaces have hard limits (typically 1–100 Gbps). More importantly:
- Bandwidth is shared: a noisy neighbour on the same host or switch saturates the link
- Serialization/deserialization CPU scales with payload size
- Large payloads amplify the latency fallacy (a 100MB payload at 1Gbps takes 800ms regardless of RTT)

### Design Implications

- Never return more data than the caller needs (GraphQL field selection, projections)
- Compress payloads for large cross-datacenter transfers (Snappy, Zstd)
- Use streaming for large objects; never buffer entire blobs in memory
- Design for P99 bandwidth, not average bandwidth

---

## 4. "The Network Is Secure"

### The Assumption

Data sent between services within a datacenter is safe. Only traffic crossing the perimeter needs encryption.

### The Reality

The Cloudflare/Google BeyondCorp model (and every post-Snowden security review) demolished this. Lateral movement in a breached datacenter is trivial over unencrypted east-west traffic. mTLS between services is now table stakes.

---

## 5. "Topology Doesn't Change"

### The Assumption

The network topology — which nodes are reachable from which — is static. Services have fixed IPs.

### The Reality

In a cloud environment:
- VMs are created and destroyed dynamically
- Kubernetes pods have ephemeral IPs and are rescheduled constantly
- Load balancer IPs change during failovers
- DNS TTLs cause stale lookups that persist for minutes

A service that caches a DNS result and doesn't respect TTL will route to a dead IP for the entire TTL window. This is a common source of "it worked on staging" failures — staging has lower churn than production.

---

## 6. "There Is One Administrator"

### The Assumption

One team controls everything. Changes are coordinated. Rollbacks are centralized.

### The Reality

Large systems are operated by hundreds of teams. Changes to shared infrastructure happen without coordination. The classic failure mode: Team A deploys a change that is backward-compatible with Team B's current production version, but not with the next version Team B is about to deploy. The two changes together cause an outage that neither team can diagnose alone.

This fallacy motivates **schema versioning**, **API versioning**, and **feature flags**: every change must be safe to deploy independently of others.

---

## 7. "Transport Cost Is Zero"

This is distinct from latency (fallacy 2). Serialization, encryption, compression, and routing all consume CPU. At scale, the overhead of your serialization format is not negligible. Protocol Buffers beats JSON by 3–10× on CPU and 2–5× on bytes; FlatBuffers eliminates deserialization entirely.

The implication: protocol choice is an architectural decision, not an implementation detail.

---

## 8. "The Network Is Homogeneous"

### The Assumption

All network paths have similar characteristics.

### The Reality

A multi-cloud deployment mixes AWS Nitro instances, GCP Hana networking, and on-prem with a site-to-site VPN. The latency and reliability of each path differ by orders of magnitude. A service that works well on AWS us-east-1 → us-east-1 may be unacceptably slow on us-east-1 → gcp-europe-west1 because the VPN adds 2× latency and 10× jitter.

---

## Partial Failure: The Hardest Problem

All 8 fallacies share a common core: **partial failure**. In a local system, components either work or they don't. In a distributed system, components can be:

```
Node / Component State Space
────────────────────────────────────────────────────────
State                   What the caller sees
────────────────────────────────────────────────────────
Running normally        Correct response
Slow (GC, overload)     Correct response after long delay
Network partition       Timeout — no response
Crashed before write    Error (or timeout) — write didn't happen
Crashed after write     Timeout or delayed success — write DID happen
Corrupted               Incorrect response with no indication of error
Byzantine               Arbitrary, possibly malicious behavior
────────────────────────────────────────────────────────
```

The "crashed after write" row is the killer. If a service crashes after committing a write but before sending the ACK, the caller sees a timeout — identical to the "did not receive" case. The caller **cannot distinguish** between these two cases without additional information (idempotency keys, 2PC, Saga compensations — all covered in later modules).

### The Two Generals Problem (Preview)

```
                    General A ─────────── messenger ─────────── General B
                         │                    │                     │
                         │   "Attack at dawn" │                     │
                         │ ──────────────────►│ ? (may be lost)     │
                         │                    │────────────────────►│
                         │                    │                     │
                         │   "I confirm"      │                     │
                         │ ◄──────────────────│ ? (may be lost)     │
                         │◄───────────────────│                     │
```

Two generals coordinating an attack can never be 100% certain both will act — the last message in any exchange can always be lost, leaving the sender uncertain whether the receiver confirmed. This is a **provably unsolvable** problem over an unreliable channel. It maps directly to distributed commit protocols: the reason 2PC has failure modes that require a coordinator is because the problem is fundamentally hard.

---

## GitHub Incident: October 21, 2018 (Deep Dive)

Timeline:
```
16:34 UTC  network link between US-East and EU datacenter degrades (43ms disruption)
16:35      MySQL primary (US-East) loses contact with replica (EU)
16:35      Orchestration tool promotes EU replica to primary
16:35      US-East primary also continues accepting writes (split-brain)
16:36      Network link restored — both primaries have diverging write histories
16:40      Engineers detect split-brain, begin manual investigation
21:02      Decision: roll back EU writes, replay from US-East primary
05:12 +1   Service fully restored
```

The 43-millisecond disruption triggered an automated failover that created a 24-hour incident. The lesson: automated failover without sufficient evidence (just a 43ms blip) violates the principle that **timeouts are ambiguous**. The orchestration tool assumed "no response = dead" when the reality was "no response = slow (43ms)."

---

## Debugging

**1. Inject artificial latency in tests.** Use tools like `tc netem` (Linux traffic control) or Toxiproxy to add configurable delay, packet loss, and corruption to network calls in your test suite. Many "this only happens in production" bugs reproduce immediately with 50ms latency + 0.1% loss.

**2. Never use `socket.connect` timeout = 0.** A missing or infinite timeout means your thread hangs forever on a partitioned downstream. Set explicit connect and read timeouts, and ensure they are shorter than your upstream's timeout minus expected processing time.

**3. Distinguish timeout from error.** A 503 means "service is down." A timeout means "I don't know." Code that treats timeouts as errors and immediately retries without idempotency guarantees is the most common source of duplicate charges, duplicate messages, and duplicate database rows.

**4. Add distributed tracing from day one.** When a request is slow, you need a trace that shows every hop and its latency. Adding tracing retroactively to a system in production is expensive. W3C `traceparent` headers cost essentially nothing.

**5. Chaos-test your failover automation.** Don't trust your orchestration to do the right thing under a 43ms blip. Test it with injected delays, not just hard failures.

---

## Checkpoint

**Q1.** A service makes 20 downstream calls to independent services, each with P99 latency of 10ms. What is the approximate P99 latency for the aggregate response?

**A1.** The aggregate P99 is not 10ms. The probability that all 20 calls complete in <10ms is 0.99^20 ≈ 0.82. So roughly 18% of requests see at least one call take >10ms. The effective P99 is dominated by the maximum of 20 independent variables — roughly the latency at which 1 - (1 - x)^20 = 0.99, i.e. x ≈ 1 - 0.99^(1/20) ≈ 1 - 0.9995, meaning you need individual P9995 to achieve aggregate P99.

**Q2.** Why does the GitHub October 2018 incident illustrate fallacy #1 specifically?

**A2.** The orchestration tool assumed that a 43ms disruption meant the primary was dead (network is reliable — if I can't reach it, it's down). The network was not reliable, so the lack of response was a temporary blip, not a true failure. The failover was triggered on a false assumption, causing split-brain.

**Q3.** A client sends a payment request to a payment service and gets a timeout. The client does not know if the payment was processed. What two cases are possible, and how should a well-designed API handle this ambiguity?

**A3.** (1) The request never arrived — payment not processed. (2) The request arrived and was processed but the ACK was lost. The API should require an **idempotency key** in every mutation request. The server records the key on first processing and returns the same result on replay. The client can safely retry with the same key; if case (2) occurred, the replay returns "already done."

**Q4.** Why is "the network is homogeneous" dangerous in a multi-cloud deployment?

**A4.** Different cloud providers' networks have different latency, jitter, and reliability profiles. Code tuned for AWS us-east-1 intra-region (0.5ms RTT, <0.001% loss) may time out on a GCP→AWS cross-cloud path (20ms RTT, higher jitter). Hardcoded timeouts calibrated for one environment silently fail in another.

**Q5.** Name all 8 fallacies in order from memory.

**A5.** (1) The network is reliable. (2) Latency is zero. (3) Bandwidth is infinite. (4) The network is secure. (5) Topology doesn't change. (6) There is one administrator. (7) Transport cost is zero. (8) The network is homogeneous.

**Q6.** What is the difference between a failure and a timeout in a distributed system, and why does it matter?

**A6.** A failure (error response) tells the caller the operation did not complete. A timeout is **ambiguous**: the operation may or may not have completed. This matters because retrying an operation that did complete (without idempotency) can produce duplicate effects — double charges, duplicate messages, etc. Retrying without idempotency is safe only for failures, not for timeouts.

---

➡ Next: **Module 02 — Time, Clocks, and Ordering** — if we can't trust the network, can we trust the clock?
