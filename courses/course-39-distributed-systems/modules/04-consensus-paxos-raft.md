# Consensus: Paxos and Raft

In 2013 a bug in a distributed system at Jepsen-analyzed LinkedIn caused two nodes to both believe they were the leader of the same Raft group for a brief window — long enough for both to accept conflicting writes. The root cause was a subtle implementation error: the `requestVote` handler did not validate that the candidate's log was at least as up-to-date as the voter's. This violated Raft's Election Safety property. The incident illustrates the central challenge of consensus: the algorithm is simple to describe but trivially easy to implement incorrectly in ways that look correct under normal operation but fail catastrophically under partition + leader failure.

This module builds consensus from first principles: why it matters, the Paxos breakthrough, and Raft as an understandable, operational alternative. We include full failure scenario traces.

---

## 1. Why Consensus

A distributed system needs consensus whenever multiple nodes must **agree on a single value** in the presence of failures. Concrete instances:

- **Leader election**: which single node is the current primary (responsible for all writes)?
- **Distributed locking**: which process holds a lock at any given time?
- **Log replication**: what is the canonical sequence of operations in a replicated state machine?
- **Cluster membership**: which set of nodes is currently part of the cluster?

The safety requirement: **no two nodes should commit different values for the same decision**. The liveness requirement: **the system should eventually make progress** (not block forever).

**The FLP Impossibility Result (1985)**: Fischer, Lynch, and Paterson proved that in an asynchronous distributed system (no bounds on message delay), no deterministic consensus algorithm can guarantee both safety and liveness if even one process can fail. The practical response: make timing assumptions (the "partially synchronous" model) — assume that after some unknown global stabilization time GST, messages are delivered within a bounded time. Paxos and Raft work in the partially synchronous model.

---

## 2. Paxos

Leslie Lamport described Paxos in a 1989 technical report (finally published in 1998 as "The Part-Time Parliament"). The core idea: **consensus in two phases**, using a majority quorum to ensure that any two quorums overlap.

### Why Quorum?

With N nodes, any majority (⌊N/2⌋ + 1) guarantees that any two majorities share at least one node. That overlap node carries the "decided" value forward, preventing contradictory decisions.

```
N=5, quorum=3

Quorum 1: {A, B, C}
Quorum 2: {C, D, E}
Overlap:  {C} ← C is in both; C carries the value across
```

### Single-Decree Paxos: Reaching Consensus on One Value

**Phase 1: Prepare**

A **proposer** picks a unique proposal number `n` (monotonically increasing, globally unique by concatenating sequence number + node ID). It sends `Prepare(n)` to a quorum of **acceptors**.

An acceptor receiving `Prepare(n)`:
- If `n > max_promised_n`: update `max_promised_n = n`, respond with `Promise(n, accepted_n, accepted_v)` where `accepted_n` and `accepted_v` are the highest-numbered proposal this acceptor has previously accepted (or null).
- If `n ≤ max_promised_n`: ignore (or send `Nack`).

**Phase 2: Accept**

The proposer collects promises from a quorum. It picks the value to propose:
- If any promise included an `accepted_v`, use the value from the **highest-numbered** `accepted_n` in the responses.
- If no promise included an accepted value, use any value (this is where the application injects the actual value to commit).

Proposer sends `Accept(n, v)` to a quorum.

An acceptor receiving `Accept(n, v)`:
- If `n >= max_promised_n`: accept, reply `Accepted(n, v)`.
- Else: ignore.

If the proposer receives `Accepted(n, v)` from a quorum, **v is decided**. The proposer broadcasts `Decide(v)`.

```
Prepare/Promise Phase:
  Proposer P       Acceptor A    Acceptor B    Acceptor C
      │                │             │             │
      │─── Prepare(1) ─►             │             │
      │                │             │             │
      │◄── Promise(1,∅,∅)            │             │
      │─────────────────────────── Prepare(1) ─────►
      │◄─────────────────────────── Promise(1,∅,∅) ─
      │─────────────── Prepare(1) ──►              │
      │◄────────────── Promise(1,∅,∅)              │

Accept Phase (proposer picks value V):
      │─── Accept(1,V) ─►            │             │
      │◄── Accepted(1,V)             │             │
      │─────────────────────────── Accept(1,V) ────►
      │◄─────────────────────────── Accepted(1,V) ─
      │  Quorum of 2 Accepted responses → V is decided
```

### Multi-Paxos: Replicating a Log

Single-decree Paxos agrees on one value. Multi-Paxos uses a **stable leader** (the one who last won Phase 1) to skip Phase 1 for subsequent slots:

1. Leader runs Phase 1 for all future slots (once, with a large `n`)
2. For each log slot `i`, leader directly runs Phase 2 (`Accept(i, n, v)`)
3. If the leader fails, any node can run Phase 1 to become the new leader, but must handle potentially uncommitted values in the log

**Gaps**: If the leader accepts `Accept(5, ...)` and crashes before Phase 2 for slot 5 completes, the new leader must learn what was (or wasn't) accepted at slot 5 by running Phase 1 for that slot. This "gap handling" and "in-progress entry" problem is the main source of Paxos implementation complexity.

**Paxos Made Simple complexity**: Leslie Lamport's simplified description is 14 pages. A production Multi-Paxos implementation handling leader changes, log gaps, snapshots, and membership changes is thousands of lines of carefully tested code.

---

## 3. Raft: Consensus for Understandable Systems

Raft (2014, Ongaro and Ousterhout) was designed specifically to be more understandable than Paxos. It decomposes consensus into three problems: leader election, log replication, and safety. We'll cover all three.

### Node States

```
         ┌──────────────────────────────────────────────────┐
         │                                                    │
         ▼               timeout,                            │
     Follower ─────────────────────► Candidate              │
         ▲               starts election      │              │
         │                                    │wins election │
         │             receives               ▼              │
         └────────────── RPC ─────────────── Leader ────────┘
                     from leader                   discovers higher term
```

Every node starts as a **Follower**. If a Follower doesn't receive a heartbeat from the leader within the **election timeout** (typically 150–300ms), it becomes a **Candidate** and starts an election.

### Terms

Raft divides time into **terms**, numbered monotonically. Each term begins with an election. If a candidate wins, it serves as leader for the entire term. Terms are the "logical clock" of Raft:

```
Term: ─── 1 ──────── 2 ──── 3 ───── 4 ──────────────────►
           │          │      │       │
       Leader A   split  Leader C  Leader C (continuing)
                   vote
                   (no leader)
```

If a node sees a term number higher than its own (in any RPC), it immediately reverts to Follower and updates its term. This prevents a partitioned former leader from accepting writes.

### Leader Election

A Candidate votes for itself and sends `RequestVote(term, candidateId, lastLogIndex, lastLogTerm)` to all other nodes.

A node grants its vote if:
1. `term >= currentTerm` (candidate is not behind)
2. `votedFor` is null or `candidateId` (hasn't voted for another candidate this term)
3. **Candidate's log is at least as up-to-date as voter's log** — this is the critical safety check:
   - Candidate's `lastLogTerm > voter's lastLogTerm`, OR
   - `lastLogTerm == voter's lastLogTerm` AND `lastLogIndex >= voter's lastLogIndex`

If a Candidate receives votes from a majority, it becomes Leader and immediately sends heartbeats to all Followers (empty `AppendEntries` RPCs).

```
Election with 5 nodes (A, B, C, D, E):
  A is leader, term=1
  Network partition: A is isolated, B-E form a majority

  B's election timeout fires:
  B: term=2, votes for self → sends RequestVote(term=2, ...) to C, D, E
  C receives: term=2 > term=1, B's log is as up-to-date → grants vote
  D receives: same → grants vote
  E receives: same → grants vote (but only 3 needed)
  B gets 3 votes (majority of 5) → becomes Leader for term=2
  B sends AppendEntries(term=2) to C, D, E as heartbeats
  
  A is now a partitioned former leader (term=1)
  A's writes are rejected by C, D, E: "term=1 < currentTerm=2"
```

### Log Replication

The leader receives client commands and appends them to its log as new entries:

```
Leader's log:   index: 1  2  3  4  5
                term:  1  1  1  2  2
                cmd:   x=1 y=2 z=3 x=4 y=5
                                    ^
                                    committed up to here
```

Leader sends `AppendEntries(term, leaderId, prevLogIndex, prevLogTerm, entries[], leaderCommit)` to all Followers.

**Log Matching Property** (central to Raft safety):
1. If two entries in different logs have the same index and term, they store the same command.
2. If two entries have the same index and term, all preceding entries are also identical.

The property is enforced by the **consistency check**: a Follower rejects `AppendEntries` if `prevLogIndex` and `prevLogTerm` don't match its own log at that position. The leader then decrements its `nextIndex` for that Follower (using binary search for efficiency) and retries. This repair process eventually brings the Follower's log into alignment with the leader's.

```
Log Replication Trace — 3 nodes (L=Leader, F1, F2):

Time  Action                    L log       F1 log      F2 log
────────────────────────────────────────────────────────────────
t1    Client sends "x=1"        [1:x=1]     []          []
      L appends, sends AE
t2    F1 receives AE            [1:x=1]     [1:x=1]     []
      F2 is slow                            ACK→
t3    F2 receives AE            [1:x=1]     [1:x=1]     [1:x=1]
      L receives ACK from F1              ← ACK
      Majority (L+F1=2/3) → commit index=1
t4    L sends next AE with      [1:x=1,     [1:x=1,     [1:x=1]
      leaderCommit=1            2:y=2]      2:y=2]
      (F2 learns commit in next AE)
```

### Safety: Leader Completeness

A key Raft guarantee: **if a log entry is committed in a given term, it will be present in the logs of all future leaders**.

This is enforced by the election restriction: a node only votes for a candidate whose log is at least as up-to-date as its own. Since committed entries are present in a majority, and the new leader needs a majority vote, the new leader's log must include all committed entries.

```
Scenario: Entry at index 3 (term=2) committed. Leader crashes. Election.

Candidates:
  Node B: log = [1,1,2]  ← has committed entry at index 3
  Node C: log = [1,1,1]  ← missing the committed entry

For C to win, it needs votes from B. But B's log is more up-to-date at index 3
(B's lastLogTerm=2 > C's lastLogTerm=1) → B refuses to vote for C.
C cannot win the election → safety preserved.
```

### Membership Changes

Adding or removing nodes from a Raft cluster requires care: a naive approach can create two majorities simultaneously (the "split-brain during membership change" problem).

Raft's solution: **joint consensus** (the original paper) or **single-server changes** (the simpler approach):
- Add/remove one server at a time
- Each change is committed as a log entry
- The new membership takes effect as soon as the log entry is committed

Single-server changes are safe because adding/removing one server cannot split a majority into two non-overlapping majorities.

### Snapshots

Raft logs grow unboundedly. Snapshots compact the log: a node takes a snapshot of its state machine at some committed log index, then discards all log entries up to that index. When a Follower is severely behind (its `nextIndex` is before the leader's `snapshotIndex`), the leader sends `InstallSnapshot` RPC instead of replaying the full log.

```
Before snapshot:   log = [e1, e2, e3, e4, e5, e6, e7, e8]
                                              ^ committed at index 6

Take snapshot at index 6:
  Snapshot: {state_machine_state, lastIncludedIndex=6, lastIncludedTerm=2}
  Discard entries 1-6

After snapshot:    snapshot[1-6] + log = [e7, e8]
```

---

## 4. Raft Failure Scenarios

### Scenario A: Leader Crashes Before Commit

```
State: L has 3 entries, F1 and F2 have 2 entries.
L commits entry 3 to its own log.
L sends AppendEntries(entry=3) to F1, F2.
L crashes before receiving ACKs.

Election: F1 or F2 becomes leader.
Entry 3 is in L's log but NOT in a majority → it is NOT committed.
New leader's log: only 2 entries.
New leader appends entry 3' (from client retry) → overwrites what L had at index 3.
Result: L's uncommitted entry 3 is never committed; client retries and gets entry 3'.
Safety: preserved — entry 3 was never committed, so overwriting it is correct.
```

### Scenario B: Old Leader Returns After Partition

```
L (term=1) was partitioned. B became L (term=2), committed entries 10–20.
L's partition heals. L is now a stale leader (term=1).

L sends AppendEntries(term=1) to any follower.
Follower: "term=1 < currentTerm=2" → rejects, sends back {success:false, term:2}
L: sees term=2 > term=1 → immediately steps down to Follower, updates term=2.
L's uncommitted entries (if any) are overwritten by entries from the new leader.
```

### Scenario C: Cascading Election Timeout (Livelock)

If election timeouts are not randomized, all Followers may time out simultaneously, all become Candidates, and all split the vote — no majority formed. Raft breaks this by randomizing election timeouts across a range (e.g., 150–300ms). The probability of two nodes timing out at exactly the same millisecond is very low.

---

## Debugging

**1. Check term numbers in logs.** If a node's term is significantly lower than the cluster's current term, it was partitioned. If it's higher, it may have participated in an election that the current leader's partition prevented.

**2. Monitor leader election frequency.** More than one election per hour on a stable network indicates either network instability (packet loss causing heartbeat timeouts) or misconfigured election timeouts (too aggressive relative to your network RTT).

**3. Verify the election restriction in your implementation.** The most common Raft bug: a node grants a vote without checking log up-to-dateness. Test by forcing a Follower with a longer log to run an election against a Candidate with a shorter log — the Follower must refuse to vote.

**4. Watch for "commit index not advancing."** If new entries are appended to the leader's log but `commitIndex` doesn't advance, the leader is not receiving quorum acknowledgements. Check for Follower crashes, network partitions, or a mismatch in the leader's `nextIndex` for each Follower.

**5. Snapshot size and InstallSnapshot latency.** If snapshots are large (>1GB), `InstallSnapshot` RPC will stall a recovering Follower for minutes. Monitor snapshot size and use incremental snapshots if possible.

---

## Checkpoint

**Q1.** Why does Raft require that a Candidate's log must be "at least as up-to-date" as a voter's log to receive a vote? What failure does this prevent?

**A1.** It prevents a node with a stale log from becoming leader and overwriting committed entries. Without this check, a partitioned node with an old log could win an election (by being lucky with timing) and overwrite entries that were already committed on the majority — violating Leader Completeness and the commitment guarantee.

**Q2.** A 5-node Raft cluster loses 2 nodes. Can it still commit new entries? Can it still serve reads from the leader?

**A2.** A 5-node cluster requires a majority of 3. With 3 nodes remaining, the leader (if alive) can receive acknowledgements from itself + 1 other = 2, which is not a majority. Wait — with 3 remaining nodes, the leader + 2 followers all respond → 3/5 is a majority. So yes: a 5-node cluster losing 2 nodes still has a majority of 3 and can commit entries.

**Q3.** What is the "Log Matching Property" in Raft and how is it maintained?

**A3.** If two log entries at the same index have the same term, then the logs are identical at all entries up to that index. It is maintained by the `AppendEntries` consistency check: a Follower rejects `AppendEntries` if `prevLogIndex` and `prevLogTerm` don't match its own log. The leader backs up and retries until the Follower's divergence point is found, then overwrites from that point.

**Q4.** Single-Decree Paxos requires 2 RTTs per value. Multi-Paxos reduces this to 1 RTT for subsequent values. How?

**A4.** In Multi-Paxos, the stable leader runs Phase 1 (Prepare/Promise) once for all future slots with a large proposal number, then runs only Phase 2 (Accept/Accepted) for each new value. As long as the leader doesn't change, Phase 1 is not repeated per value.

**Q5.** Explain what a Raft "term" is and what happens when a node discovers a message with a higher term than its own.

**A5.** A term is a monotonically increasing logical epoch. Each election attempt increments the term. When a node receives any RPC with a higher term than its own, it immediately reverts to Follower, updates its term to match, and clears its `votedFor`. This ensures that old leaders immediately step down when they rejoin the network.

---

➡ Next: **Module 05 — Replication and Quorums** — how systems like DynamoDB implement leaderless replication without consensus.
