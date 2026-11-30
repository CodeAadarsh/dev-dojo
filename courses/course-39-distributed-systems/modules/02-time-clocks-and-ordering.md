# Time, Clocks, and Ordering

In 2012 a time synchronization misconfiguration caused some AWS EC2 instances to have system clocks that drifted backward by several hours after an NTP resync. Applications using `System.currentTimeMillis()` for ordering events observed timestamps going backward — log entries appearing to precede the events that caused them, cache TTLs expiring instantly, and distributed locks releasing before their timeout. The lesson: **wall-clock time in a distributed system is not a reliable source of event ordering**.

This module builds the complete picture of distributed time: why physical clocks drift and what NTP/PTP do about it, why logical clocks (Lamport, vector, HLC) provide stronger ordering guarantees than physical clocks, and how Google Spanner uses hardware-synchronized clocks to achieve external consistency without coordination.

---

## 1. Physical Clocks and Their Failures

Every modern computer has a quartz crystal oscillator that generates electrical pulses at a nominal frequency (typically 10–100 MHz). The CPU derives its idea of "current time" by counting these pulses since an epoch (usually Unix epoch: January 1, 1970). The problem: crystals are not perfect. They drift.

### Drift Rate

```
Crystal quality        Typical drift
──────────────────────────────────────
Commodity quartz       ±1–100 ppm
Temperature-compensated ±0.1–1 ppm
GPS-disciplined OCXO   ±0.0001 ppm
Atomic clock (Cs)      ±10^-13 ppm
──────────────────────────────────────

At ±1 ppm:   1 second of error accumulates every ~11.6 days
At ±100 ppm: 1 second of error accumulates every ~2.8 hours
```

This means two servers in the same datacenter that never sync their clocks will diverge by hundreds of milliseconds per hour. Comparing "timestamp from server A" with "timestamp from server B" tells you nothing about which event actually happened first.

### Leap Seconds

Every 1–2 years, the International Earth Rotation and Reference Systems Service (IERS) inserts or removes a "leap second" to keep UTC in sync with UT1 (astronomical time). This causes system clocks to either repeat a second (23:59:60 → 00:00:00) or skip one. Applications that assume `time.now()` is strictly monotonically increasing break. Linux kernels with `CLOCK_REALTIME` are not monotonic; `CLOCK_MONOTONIC` is monotonic but not epoch-based.

**Cloudflare leap second incident (2016):** Cloudflare's Go-based DNS resolver used `time.Now()` which returned a negative duration when the leap second caused the clock to briefly go backward. The resulting negative timeout caused ~0.2% of Cloudflare's DNS queries to fail.

### NTP (Network Time Protocol)

NTP is a hierarchical protocol. Time sources form a **stratum** tree:
- **Stratum 0**: atomic clocks, GPS receivers (not on the network)
- **Stratum 1**: servers directly connected to stratum-0 sources
- **Stratum 2**: servers that sync to stratum-1 (most cloud servers)
- **Stratum 3+**: clients that sync to stratum-2

```
Stratum 0:  Atomic / GPS
                │
Stratum 1:  time.google.com   ntp.pool.org   ...
                │
Stratum 2:  Your datacenter NTP server
                │
Stratum 3:  Your EC2 instance / VM
```

NTP estimates one-way delay by measuring round-trip time (RTT) and assuming symmetric delay (RTT/2 each way). It then slews the clock (slowly adjusts rate) to converge to the reference. Modern NTP achieves ±1–100ms on the public internet, ±0.1–1ms on a local LAN.

**Critical limitation**: NTP syncs to wall-clock time but cannot guarantee that two servers' clocks are within N milliseconds of each other without measuring that uncertainty and exposing it to the application. Applications that need strong guarantees must account for clock uncertainty.

### PTP (Precision Time Protocol, IEEE 1588)

PTP uses hardware timestamping in the NIC to eliminate OS scheduling jitter from the timestamp. It achieves ±1–10 µs on a local network. Used in high-frequency trading, telecom (5G), and by Google Spanner's TrueTime infrastructure.

---

## 2. Lamport Clocks: Logical Time

Leslie Lamport's 1978 paper "Time, Clocks, and the Ordering of Events in a Distributed System" introduced the concept of **logical time** — a way to impose a consistent ordering on events without relying on physical clocks.

### The Happens-Before Relation

Lamport defined **happens-before** (`→`) with three rules:

1. If `a` and `b` are events in the same process and `a` comes before `b`, then `a → b`.
2. If `a` is the sending of a message and `b` is the receipt of that message, then `a → b`.
3. If `a → b` and `b → c`, then `a → c` (transitivity).

If neither `a → b` nor `b → a`, then `a` and `b` are **concurrent** (`a ∥ b`). Concurrent events cannot be ordered — they may have happened in any order, or truly simultaneously.

### Lamport Clock Algorithm

Each process maintains a counter `L`:

```
On any internal event:
  L = L + 1

On sending a message:
  L = L + 1
  attach L to message

On receiving a message with timestamp T:
  L = max(L, T) + 1
```

```
        Process 1       Process 2       Process 3
        L=0             L=0             L=0

L=1: a  │               │               │
         │               │               │
L=2: b  │──────── m1 ──►│ L=max(0,2)+1=3 (c)
         │               │               │
         │               │ L=4: d        │
         │               │               │
         │               │──────── m2 ──►│ L=max(0,4)+1=5 (e)
         │               │               │
L=3: f  │               │               │ L=6: g
```

Lamport clocks provide a **total order** (break ties by process ID). They correctly capture happens-before: if `a → b` then `L(a) < L(b)`. But the converse is **not** true: `L(a) < L(b)` does **not** imply `a → b`. Two concurrent events can have any Lamport timestamp relationship.

**Limitation**: You cannot use Lamport timestamps to determine if two events are concurrent. If `L(a) < L(b)`, either `a → b` or `a ∥ b` — you can't tell.

---

## 3. Vector Clocks: Tracking Causality

Vector clocks, introduced independently by Colin Fidge and Friedemann Mattern in 1988, fix the Lamport limitation. They track not just order but **causality**.

### Algorithm

Each process `i` maintains a vector `V[1..N]` where N is the number of processes:

```
On any internal event at process i:
  V[i] = V[i] + 1

On sending a message from process i:
  V[i] = V[i] + 1
  attach V to message

On receiving a message M at process j with timestamp V_m:
  V[j] = V[j] + 1
  V[k] = max(V[k], V_m[k])  for all k ≠ j
```

### Comparison Rules

Given vectors A and B:
- `A == B` iff `A[i] == B[i]` for all i
- `A < B` (A happened-before B) iff `A[i] <= B[i]` for all i, AND `A[j] < B[j]` for some j
- `A ∥ B` (concurrent) iff neither `A < B` nor `B < A`

```
        P1              P2              P3
        [1,0,0]         [0,0,0]         [0,0,0]

a:[1,0,0]│               │               │
          │──── m1 ──────►│               │
          │       b:[1,1,0]               │
          │               │──── m2 ──────►│
          │               │       c:[1,1,1]│
c:[2,0,0]│               │               │

Is a < c?  [1,0,0] < [1,1,1]?
  1 <= 1, 0 <= 1, 0 <= 1 and at least one strictly less → YES, a → c

Is a ∥ b? a=[1,0,0], b=[1,1,0]
  1 <= 1, 0 <= 1, 0 <= 0 → a < b → NOT concurrent, a → b
```

Vector clocks are used by DynamoDB (for detecting conflicting concurrent writes), Riak, and distributed version control systems.

**Cost**: O(N) space per message, where N is the number of processes. At scale (thousands of microservices), this becomes prohibitive — dynamic vector clocks and plausible clocks are approximations used in practice.

---

## 4. Hybrid Logical Clocks (HLC)

HLC, introduced by Kulkarni et al. (2014), combines physical time and logical time. The goal: preserve Lamport causality while keeping timestamps close to physical wall-clock time (enabling human-readable timestamps, TTLs, and time-range queries).

### HLC Algorithm

Each node maintains `(l, c)` where `l` is the "physical" component (NTP time) and `c` is the logical counter:

```
On local event or send at node j:
  l_new = max(l_j, pt())   # pt() = physical time now
  if l_new == l_j:
    c_j = c_j + 1
  else:
    c_j = 0
  l_j = l_new

On receive(l_m, c_m) at node j:
  l_new = max(l_j, l_m, pt())
  if l_new == l_j == l_m:
    c_j = max(c_j, c_m) + 1
  elif l_new == l_j:
    c_j = c_j + 1
  elif l_new == l_m:
    c_j = c_m + 1
  else:
    c_j = 0
  l_j = l_new
```

```
Node A (pt=100)      Node B (pt=98)       Node C (pt=102)
HLC: (100, 0)        HLC: (98, 0)         HLC: (102, 0)

event a: (100, 1)
send m1 ─────────────►
                       receive m1:
                       l_new=max(98,100,98)=100
                       100==l_m→ c=(0)+1=1
                       B: (100, 1)
                       send m2 ──────────────►
                                              receive m2:
                                              l_new=max(102,100,102)=102
                                              102=l_j→ c=0+1=1
                                              C: (102, 1)
```

HLC guarantees: `e → f` implies `hlc(e) < hlc(f)` (using lexicographic comparison of `(l,c)`). The `l` component never drifts more than the NTP uncertainty bound from physical time.

---

## 5. Google Spanner TrueTime

Google Spanner, described in the 2012 OSDI paper, achieves **external consistency** (linearizability across globally distributed transactions) by directly exposing clock uncertainty to the application layer through the **TrueTime API**.

### TrueTime API

```
TT.now()    → TTInterval {earliest: Timestamp, latest: Timestamp}
TT.after(t) → bool  (returns true if t is definitely in the past)
TT.before(t)→ bool  (returns true if t is definitely in the future)
```

`TT.now()` returns an interval `[earliest, latest]` such that the true current time is **guaranteed** to be within that interval. Google achieves ε (epsilon) = 1–7ms uncertainty by deploying GPS receivers and atomic clocks in every datacenter as time masters, and disciplining all servers' clocks using NTP from those masters.

### Commit Wait

To ensure transaction T1 that commits before T2 (in real time) has a lower Spanner timestamp:

```
Assign commit timestamp s_i = TT.now().latest
Wait until TT.after(s_i)   ← this ensures real time > s_i
Then commit
```

The "commit wait" ensures that by the time a commit is visible, real time has definitely advanced past the commit timestamp. This guarantees: if T1 commits before T2 starts, then `s_1 < s_2`.

The commit wait costs ~2ε ≈ 2–14ms per transaction. For read-only transactions (the majority), Spanner can serve them at a chosen timestamp in the past without any locking.

```
              T1 commits           T2 commits
Timeline: ─────────┬────────────────────┬──────────►
                    │                    │
              s1=TT.now().latest   s2=TT.now().latest
                    │                    │
              wait until           wait until
              TT.after(s1)         TT.after(s2)
                    │
              commit visible
              (real time > s1)
```

### Why This Matters

TrueTime allows Spanner to serialize global transactions **without a central coordinator** by using bounded clock uncertainty + commit wait as the synchronization primitive. No other production system does this — it requires the hardware investment in GPS/atomic clocks that Google has but most companies don't.

The alternative used by CockroachDB (Spanner-inspired) is to use HLC + read restarts: if a transaction reads a value with a timestamp that might be causally after the transaction's start time (within the uncertainty window), the transaction is restarted with a later timestamp.

---

## Debugging

**1. Never compare timestamps from two different nodes directly.** Use vector clocks or Lamport clocks for event ordering within your system. Physical timestamps are only valid for human-readable display and coarse-grained TTLs.

**2. Use `CLOCK_MONOTONIC` for measuring elapsed time.** `CLOCK_REALTIME` jumps backward on NTP corrections. For timing how long an operation took, always use `CLOCK_MONOTONIC`.

**3. Monitor NTP offset on all nodes.** A `chronyc tracking` or `ntpq -p` drift exceeding 10ms warrants investigation. Add this to your SLO dashboards.

**4. For distributed locks, use logical time + leader leases.** A distributed lock that expires at "real time T" is broken if the lock holder's clock is ahead. Lock leases should be expressed as "current leader lease valid for X more heartbeats" (logical) rather than "expires at time T" (physical).

**5. When debugging event ordering in logs, include vector clocks or at minimum Lamport timestamps.** Logs that only have wall-clock timestamps from multiple nodes are unreliable for causal analysis when logs are from different nodes.

---

## Checkpoint

**Q1.** A process receives a message with Lamport timestamp 10. Its current local timestamp is 7. What is its timestamp after processing the receive event?

**A1.** `max(7, 10) + 1 = 11`. The rule is `L = max(L_local, L_message) + 1`.

**Q2.** Process A has vector clock `[3, 1, 0]`. Process B has vector clock `[2, 2, 0]`. Are these events causally related or concurrent?

**A2.** Check A < B: `3 <= 2`? NO. Check B < A: `2 <= 3, 2 <= 1`? `2 <= 1` is NO. Neither dominates the other — they are **concurrent** (`A ∥ B`).

**Q3.** Why do Lamport timestamps fail to identify concurrent events?

**A3.** Because `L(a) < L(b)` is a necessary but not sufficient condition for `a → b`. Two concurrent events can have any ordering of Lamport timestamps. Only vector clocks provide the bidirectional guarantee: `A < B ↔ a → b`.

**Q4.** Google Spanner's TrueTime commit wait introduces ~2–14ms of latency per write transaction. Why is this unavoidable given the design?

**A4.** The wait ensures that real-world time advances past the commit timestamp before the commit becomes visible. This is necessary because TrueTime's interval `[earliest, latest]` has up to ε uncertainty — the transaction must wait until the latest possible "now" timestamp is definitely in the past, so any subsequent transaction sees a later physical time and therefore a later timestamp.

**Q5.** What is the difference between NTP and PTP, and in what scenario would you choose PTP?

**A5.** NTP syncs time via software timestamping in the kernel, achieving ±1–100ms. PTP uses hardware timestamping in the NIC, eliminating OS jitter, achieving ±1–10µs. Choose PTP when you need sub-millisecond clock synchronization (HFT, 5G, or Spanner-style external consistency in an environment where you control the hardware).

**Q6.** Why does the Go standard library's time.Now() (which uses CLOCK_REALTIME under the hood) break on leap second insertion?

**A6.** At a leap second, CLOCK_REALTIME is stepped backward (or paused) so that UTC stays aligned with astronomical time. Code computing `endTime - startTime` or `time.Since(t)` sees a negative duration, causing timeouts, TTL calculations, and rate limiters to malfunction.

---

➡ Next: **Module 03 — CAP and PACELC Theorems** — now that we understand time and partial failure, we can reason about what consistency guarantees are achievable.
