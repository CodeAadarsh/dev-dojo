#!/usr/bin/env bash
# setup.sh — plants the Two Generals rubric challenge
set -euo pipefail

WORK="$HOME/.kube-dojo-work/course-39/10-two-generals-rubric"
mkdir -p "$WORK"

cat > "$WORK/rubric.md" << 'MDEOF'
# Two Generals Rubric

Classify each scenario as:
  A) SOLVABLE — can be handled correctly with standard distributed protocols
  B) FUNDAMENTALLY IMPOSSIBLE — the Two Generals problem applies; no protocol can guarantee correctness

---

**Scenario 1**: An e-commerce checkout service needs to atomically deduct inventory AND charge the
customer's card. If either operation fails, neither should complete. The network between the
inventory service and payment service is reliable but occasionally slow (up to 5-second delays).

Is this solvable?

---

**Scenario 2**: Two independent datacenters (DC-A and DC-B) must simultaneously execute a database
schema migration at exactly the same second, without any shared clock or coordination channel.
The network between them has no guaranteed delivery time (could take 0ms to ∞).

Is this solvable?

---

**Scenario 3**: A flight booking system needs to ensure that when a seat is booked, the payment
is always collected — but it's acceptable if the seat is briefly "held" and then released on
payment failure (with appropriate compensation). The process can take multiple seconds and
multiple retries.

Is this solvable?

---

**Scenario 4**: A financial settlement system needs to ensure that a securities trade either
(a) debits the buyer's cash account AND credits the seller's cash account, or (b) neither
happens — with absolute certainty, even if the system crashes at any point, with no manual
recovery. The two accounts are on the same database server.

Is this solvable?

---

**Scenario 5**: Two distributed microservices must agree on whether to execute a one-time,
non-idempotent action (fire a missile, send an irreversible ACH bank transfer to an external
bank with no reversal capability). If one service executes and the other doesn't, it's
unrecoverable. The network between them is unreliable.

Is this solvable?

---

Work through each scenario and read answers.md when done.
MDEOF

cat > "$WORK/answers.md" << 'MDEOF'
# Two Generals Rubric Answers

**Scenario 1: SOLVABLE**
This is exactly what 2PC (or Saga) is designed for. The deduct-and-charge problem is a
distributed transaction with well-defined failure modes. 2PC with a durable coordinator gives
atomic commit. A Saga gives eventual consistency with compensations. The "reliable but slow"
network constraint makes this solvable — messages are eventually delivered (crash-stop model).
The Two Generals problem only applies when messages can be permanently lost.

**Scenario 2: FUNDAMENTALLY IMPOSSIBLE**
This is the purest form of the Two Generals problem. Without a reliable coordination channel
and no shared clock, there is no protocol that can guarantee both DCs execute at EXACTLY the
same second with 100% certainty. Any "execute at time T" scheme can fail: the message carrying
time T might arrive late, or one DC might crash just before T. Practical solution: use a
coordinator (a third party) that each DC polls; accept that the migration may execute within
a window of ~10ms, not exactly simultaneously.

**Scenario 3: SOLVABLE**
This is the Saga pattern. The booking is eventually consistent: reserve seat → charge payment →
confirm seat (or compensate). Temporary "hold" state + compensation on failure makes this
solvable. No need for simultaneous atomic commitment. The key: semantic correctness (customer
doesn't get double-charged, seat isn't double-booked) is achievable via idempotency and
compensations.

**Scenario 4: SOLVABLE**
Both accounts on the same database server = single-node ACID transaction. This is trivially
solvable: `BEGIN; UPDATE cash SET balance=balance-100 WHERE id=buyer; UPDATE cash SET
balance=balance+100 WHERE id=seller; COMMIT;` with the database's atomicity guarantee. This is
NOT a distributed systems problem at all — it's a local transaction.

**Scenario 5: FUNDAMENTALLY IMPOSSIBLE (with 100% certainty)**
If the action is truly irreversible and both parties must execute (or neither does), and the
network is unreliable (messages can be permanently lost), this is exactly the Two Generals
problem. No protocol can guarantee both parties commit with absolute certainty.
Practical mitigation: make the action idempotent, use a durable log, accept that at-least-once
execution is acceptable, and design the external system to handle duplicate ACH submissions.
Most "irreversible" actions are reversible with enough engineering effort.

---

KUBE{two_generals_no_common_knowledge}
MDEOF

echo
echo "Work directory : $WORK"
echo
echo "Task           : work through rubric.md, classify 5 scenarios."
echo "                 When done: cat $WORK/answers.md"
echo
echo "Verify         : submit the flag to the platform"
