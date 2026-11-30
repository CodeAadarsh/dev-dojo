#!/usr/bin/env bash
# setup.sh — plants the CAP/PACELC rubric challenge
set -euo pipefail

WORK="$HOME/.kube-dojo-work/course-39/04-cap-pick-your-poison"
mkdir -p "$WORK"

cat > "$WORK/rubric.md" << 'MDEOF'
# CAP / PACELC Rubric Challenge

## Three Systems to Classify

Read each system description carefully. For each one, determine:
- **CAP** classification: CP or AP (partition tolerance is assumed — P is not optional)
- **PACELC** classification: PC/EL, PC/EC, PA/EL, or PA/EC

---

### System 1 — ShopCart DB

ShopCart DB is a shopping cart service. It is built on a leaderless ring of 5 nodes with
consistent hashing. All nodes accept reads and writes. The write quorum W=1 and read quorum R=1.
During a network partition between datacenter East and datacenter West, ShopCart continues
accepting both reads and writes in both datacenters independently. When the partition heals,
conflicting cart versions are merged by taking the union of items (never discarding items).
During normal operation, reads return immediately from any node without waiting for
replication acknowledgement.

**Classification**:
- CAP: ____
- PACELC: ____

---

### System 2 — LockService

LockService provides distributed mutexes. It uses a 3-node Raft cluster. All writes (lock
acquire/release) go through the Raft leader. The leader sends the operation to all followers
and waits for acknowledgement from at least 2 nodes (majority) before returning success.
During a network partition where the leader cannot reach a quorum, LockService stops accepting
lock acquisition requests and returns a "service unavailable" error. During normal operation
(no partition), every write operation waits for the Raft majority acknowledgement before
returning, adding approximately 1-2ms of latency per operation.

**Classification**:
- CAP: ____
- PACELC: ____

---

### System 3 — MetricsStore

MetricsStore collects and stores time-series metrics. It is designed for write-heavy workloads
(millions of writes per second). It uses a primary-secondary replication setup with 1 primary
and 2 secondary replicas. Writes are acknowledged by the primary immediately (before the
secondaries receive them). Reads may be served from any replica, including secondaries that may
lag by up to 30 seconds. During a partition where secondaries are unreachable, the primary
continues accepting writes and returning success. If the primary fails during a partition,
secondaries may not have the most recent writes.

**Classification**:
- CAP: ____
- PACELC: ____

---

## Five Scenario Questions

For each scenario, answer: which consistency/availability tradeoff is being made, and what
would you change and why?

**Q1.** A bank's account balance service uses DynamoDB with eventually consistent reads (default).
A customer deposits $1000 and immediately refreshes their balance page. They see their old
balance. Is this expected behavior? What should the team change?

**Q2.** A Cassandra cluster uses N=5, W=1, R=1. The engineering team claims this is "consistent
because we write to one node and read from one node." Are they correct? What is the probability
that a read returns the latest write?

**Q3.** An etcd cluster loses its leader. For 15 seconds (the re-election + stabilization time),
read and write operations return errors. A developer complains: "etcd is broken." Is etcd broken?
Is this behavior correct? What property of etcd does this demonstrate?

**Q4.** A service uses MongoDB with the default write concern (`w:1`) and reads from secondaries
(`readPreference: secondary`). After a write, the application immediately reads back the same
key and gets the old value. What is happening, and what read/write concerns would fix this?

**Q5.** Google Spanner guarantees external consistency (linearizability) globally, including across
datacenters. DynamoDB's global tables provide "eventual consistency" across regions by default.
For a financial ledger tracking account balances, which is more appropriate and why?

---

## Finding the Flag

Work through ALL three system classifications and all five scenario questions. When you are
satisfied with your analysis, run:

  cat ~/.kube-dojo-work/course-39/04-cap-pick-your-poison/answers.md

Your flag is embedded in the answer key. Extract it and submit.

**Extraction paths**:
1. Read the answers.md file directly — the flag is at the bottom of the correct answers
2. `grep KUBE ~/.kube-dojo-work/course-39/04-cap-pick-your-poison/answers.md`
3. The flag is only visible after you read answers.md — the honor system applies

Do not look at answers.md until you have genuinely worked through the analysis.
MDEOF

cat > "$WORK/answers.md" << 'MDEOF'
# CAP / PACELC Answers

## System 1 — ShopCart DB

**CAP: AP** — During a partition, ShopCart accepts reads and writes in both partitions
independently. This is availability-favoring. It is NOT CP because it doesn't refuse operations
during a partition.

**PACELC: PA/EL** — P (partition) → A (availability, continues accepting writes). E (else) →
L (latency-favoring: W=1, no quorum wait, returns immediately).

---

## System 2 — LockService

**CAP: CP** — During a partition where the leader can't reach a quorum, LockService STOPS
accepting writes. This is consistency-favoring — it refuses to accept writes that might violate
the lock invariant (two clients holding the same lock simultaneously).

**PACELC: PC/EC** — P (partition) → C (consistency, refuses operations without quorum).
E (else) → C (consistency: waits for majority ACK before returning, +1-2ms latency).

---

## System 3 — MetricsStore

**CAP: AP** — During a partition, the primary continues accepting writes. If the primary fails
during the partition, writes may be lost. This prioritizes availability over strong consistency.

**PACELC: PA/EL** — P (partition) → A (availability, continues writing). E (else) → L
(latency-favoring: writes are acknowledged before reaching secondaries, lowest possible write
latency).

---

## Scenario Answers

**Q1.** This IS expected DynamoDB behavior — eventually consistent reads may return stale data
immediately after a write. The team should use `ConsistentRead: true` on the balance read, which
routes to the primary replica and guarantees read-your-writes (at double the latency and cost).
This is a read-your-writes violation that is acceptable for a shopping cart but NOT for a bank.

**Q2.** They are WRONG. W=1, R=1, N=5: W+R=2 ≤ N=5, so reads may miss writes entirely. The
probability of reading the latest write = probability that the read goes to the same node as the
write = 1/5 = 20% (best case). The correct quorum for consistency is W+R>N: e.g. W=3, R=3 gives
W+R=6>5 with 1 node overlap guaranteed.

**Q3.** etcd is NOT broken — this is CORRECT behavior for a CP system. etcd uses Raft. Without
a quorum, Raft correctly refuses to accept new writes (a minority partition might have stale
data). The 15 seconds of unavailability is the price of CP. This demonstrates etcd's
partition behavior: Consistency over Availability.

**Q4.** `w:1` acknowledges the write after the primary commits, before replication. Reading from
a secondary that hasn't replicated yet returns stale data. Fix: set `writeConcern: {w: "majority"}`
AND `readPreference: primaryPreferred` or `readConcern: "majority"`. This ensures the write is
on a majority of nodes before ACK, and reads from a node that has the majority-committed version.

**Q5.** Google Spanner is more appropriate for a financial ledger. External consistency ensures
that if transaction T1 commits before T2 starts (in real time), T2 reads T1's writes. This is
necessary for correctness: a user can't see a stale balance after a deposit. DynamoDB's eventual
consistency could cause a customer to see an outdated balance for seconds, which is not acceptable
for financial data. The latency cost of Spanner's TrueTime commit wait (2-14ms) is acceptable
for financial transactions.

---

KUBE{cap_pacelc_partition_latency_tradeoff}
MDEOF

echo
echo "Work directory : $WORK"
echo
echo "Task           : work through rubric.md, classify the 3 systems, answer 5 scenarios."
echo "                 When done, read answers.md to find the flag."
echo
echo "Files:"
echo "  rubric.md   — the challenge"
echo "  answers.md  — answer key (and flag) — read only after working through rubric"
echo
echo "Verify         : the platform will hash your submitted flag against flag.sha256"
