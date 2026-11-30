# Distributed Transactions

In 2019 a Stripe engineer published a post-mortem of a production incident where a payment flow partially succeeded: money was debited from the customer's account but not credited to the merchant's. The root cause was a classic 2PC coordinator crash — the coordinator committed the debit transaction but crashed before sending the commit command to the merchant service. Both services were technically ACID-compliant; the multi-service transaction was not. This module covers every mechanism for achieving atomicity across distributed systems: 2PC, 3PC, Sagas, TCC, and the production-proven designs used by Google Bigtable/TiDB (Percolator) and Google Spanner/Calvin.

---

## 1. Two-Phase Commit (2PC)

2PC is the foundational distributed transaction protocol. It coordinates a commit decision across multiple participants using a **coordinator**.

### Protocol

```
Phase 1 — Prepare:
  Coordinator ──► Participant 1: "PREPARE"
  Coordinator ──► Participant 2: "PREPARE"
  Coordinator ──► Participant N: "PREPARE"

  Each Participant:
    - Writes changes to a temporary "prepare" log (undo/redo log)
    - Acquires locks on the modified rows
    - Responds YES (can commit) or NO (cannot commit — abort)

Phase 2 — Commit/Abort:
  If all responded YES:
    Coordinator ──► all Participants: "COMMIT"
    Participants apply changes, release locks, acknowledge.

  If any responded NO (or timeout):
    Coordinator ──► all Participants: "ABORT"
    Participants discard changes, release locks.
```

```
     Coordinator          P1 (orders DB)     P2 (inventory DB)
         │                     │                   │
         │── PREPARE ──────────►                   │
         │── PREPARE ──────────────────────────────►
         │                     │                   │
         │◄── YES (locked) ────│                   │
         │◄── YES (locked) ────────────────────────│
         │                     │                   │
         │── COMMIT ───────────►                   │
         │── COMMIT ───────────────────────────────►
         │                     │                   │
         │◄── ACK ─────────────│                   │
         │◄── ACK ─────────────────────────────────│
         Transaction complete                       
```

### 2PC Problems

**Problem 1: Coordinator crash after sending PREPARE but before sending COMMIT/ABORT**

Participants are in a "prepared" state — they cannot proceed independently. They hold locks, waiting for the coordinator's decision. If the coordinator is permanently lost, participants are **blocked indefinitely** (the "in-doubt" state). This is 2PC's most critical failure: it blocks even when only the coordinator fails.

```
     Coordinator CRASHES HERE ─────────────┐
         │                                  │
         │── PREPARE ──────────►            ▼  (crash)
         │── PREPARE ──────────────────────►

         P1: "I'm in prepared state. Coordinator is gone. I cannot decide.
              I hold locks on rows A and B. I will block until coordinator recovers."
         P2: same.
         → System stalls. Locks held indefinitely.
```

**Problem 2: Participant crash after PREPARE but before receiving COMMIT**

If P1 crashes after responding YES, P1 must recover its prepared transaction from its write-ahead log and await the coordinator's decision. If P1 never recovers, the coordinator must time out and abort (or handle the gap).

**Problem 3: Network partition during Phase 2**

If the coordinator sends COMMIT to P1 but can't reach P2, P1 commits and P2 is left in-doubt. The state diverges until P2 recovers and contacts the coordinator.

### Blocking Nature

2PC is a **blocking** protocol: if the coordinator fails at the wrong moment, participants block until the coordinator recovers. This is unavoidable in the asynchronous network model (a theorem: no non-blocking 2PC protocol exists that is resilient to coordinator crashes).

---

## 2. Three-Phase Commit (3PC)

3PC adds a third phase to eliminate the blocking condition, by adding a "pre-commit" phase:

```
Phase 1 — CanCommit: same as 2PC Prepare (gather YES/NO votes)
Phase 2 — PreCommit: coordinator sends "PRE-COMMIT" (everyone knows outcome will be COMMIT)
Phase 3 — DoCommit: coordinator sends "DO-COMMIT"
```

The key: in 3PC, if a participant has received PRE-COMMIT, it **knows the decision will be COMMIT**. If the coordinator crashes after sending PRE-COMMIT, any participant can take over and send DO-COMMIT on behalf of the coordinator. Participants that have not received PRE-COMMIT will time out and abort.

**Limitation**: 3PC is non-blocking only in the **fail-stop** model (nodes crash cleanly). Under a network partition (which is the more realistic failure mode), 3PC can produce split-brain: one partition proceeds with COMMIT, another times out and ABORTs.

In practice, 3PC is rarely used in production. Its complexity doesn't eliminate the fundamental problem under network partitions. Production systems use Paxos-based coordinators (Spanner, CockroachDB) or avoid distributed transactions entirely (Sagas).

---

## 3. Sagas: Long-Running Transactions Without 2PC

A **Saga** (Hector Garcia-Molina, 1987) breaks a long-running transaction into a sequence of local transactions, each paired with a **compensating transaction** that undoes its effect if a later step fails.

```
Saga steps:            T1 ──► T2 ──► T3 ──► T4
Compensations:         C1     C2     C3     C4

Happy path:   T1 → T2 → T3 → T4  (all succeed)
Failure at T3: T1 → T2 → T3-fails → C2 → C1  (undo T1 and T2)
              (T3 failure triggers backward compensations)
```

A compensation is **not** a rollback in the ACID sense — it's a new, forward transaction that undoes the business effect. For example:

```
Booking Saga:
  T1: Reserve hotel room         → C1: Release hotel room reservation
  T2: Charge credit card         → C2: Refund credit card
  T3: Book flight                → C3: Cancel flight booking
  T4: Send confirmation email    → C4: Send cancellation email

If T3 (flight booking) fails:
  Run C2 (refund card) then C1 (release hotel room) then C4 (send cancellation).
```

### Choreography vs Orchestration

**Choreography**: each service publishes events and reacts to events from others. No central coordinator.

```
Booking service → emits "HotelReserved" event
Flight service  ← subscribes to "HotelReserved", books flight, emits "FlightBooked"
Payment service ← subscribes to "FlightBooked", charges card, emits "PaymentComplete"
Notification    ← subscribes to "PaymentComplete", sends email
```

Choreography is decentralized but hard to reason about: the overall flow is implicit in the event topology. Debugging a failed saga requires tracing events across multiple services.

**Orchestration**: a central **orchestrator** explicitly directs each step.

```
SagaOrchestrator:
  1. POST /hotels/reserve  → await success
  2. POST /flights/book    → await success
  3. POST /payments/charge → await success
  4. POST /notifications/send
  
  On failure at step 2:
  Compensation: POST /hotels/cancel  (runs C1)
```

Orchestration makes the flow explicit and easier to monitor. The orchestrator itself becomes a potential single point of failure — but it only controls flow, not data, so its failure means the saga is paused but not corrupted.

### Saga Pitfalls

**Dirty reads**: Other transactions can read intermediate state (T1 succeeded, T2 not yet). Unlike ACID transactions, sagas do not provide isolation between concurrent sagas.

**Compensation idempotency**: Compensations must be idempotent — the orchestrator may retry them on timeout. A `POST /hotels/cancel?reservation_id=X` must be safe to call twice.

**Semantic correctness of compensations**: "Undo" is not always possible. A flight booking that has been ticketed cannot be cancelled without fees. Compensations must model real-world semantics, not just database rollbacks.

---

## 4. TCC: Try-Confirm-Cancel

TCC (Huang, 2010) is a variation of 2PC designed for microservices that want explicit control over resource locking.

```
Try phase:    Reserve resources (create a "tentative" record)
              Set an expiry timestamp on the tentative record
              Return a confirmation handle

Confirm phase: Make the reservation permanent (commit)
Cancel phase:  Release the tentative reservation (like compensation)
```

```
Payment TCC:
  Try:    POST /payments/try  → creates pending payment record, returns token
  Confirm: POST /payments/confirm/{token}  → marks payment complete
  Cancel:  POST /payments/cancel/{token}   → removes pending payment

TCC Coordinator (like 2PC coordinator):
  1. Try all services
  2. If all succeed → Confirm all
  3. If any fail → Cancel all tried services
```

TCC is explicit: the application code defines exactly what "try", "confirm", and "cancel" mean for each resource. The lock duration is bounded by the expiry on the tentative record — if the coordinator crashes, resources auto-release after expiry. This eliminates 2PC's indefinite blocking.

**Cost**: every resource must implement three endpoints. Much more code than a simple ACID transaction.

---

## 5. Percolator: Transactions on Bigtable

Google's Percolator (2010) adds ACID transactions to Bigtable (a non-transactional key-value store). It is used by TiDB (TiKV layer) and Cloud Spanner in its early form.

### Mechanism

Percolator uses **optimistic concurrency control** with a two-phase commit over Bigtable, using Bigtable's single-row atomicity as a building block.

Each row in Bigtable has three extra columns:
- `lock`: current lock holder (transaction ID + primary key) or empty
- `write`: pointer to the data version that was committed
- `data`: the actual value with a timestamp

**Transaction start**: client picks a start timestamp `ts_start` from a Timestamp Oracle (a central monotonic counter, like a mini-TrueTime).

**Read**: read the latest `write` column with timestamp ≤ `ts_start`. If a `lock` column exists for any read row, the transaction is in-progress and this transaction must wait or clean it up.

**Write (Prewrite)**: 
1. Pick one write as the "primary" lock.
2. For each write: write data with timestamp `ts_start`, write lock pointing to primary.
3. All prewrite operations must succeed (no write-write conflicts detected).

**Commit**:
1. Get commit timestamp `ts_commit` from Oracle.
2. Clear the primary lock, write `write` record pointing to `ts_start` data.
3. For each secondary: clear secondary locks, write `write` records (this can be done lazily).

**Atomicity guarantee**: the commit of the primary lock is a single Bigtable row operation (atomic). If the transaction crashes after committing the primary but before cleaning secondary locks, any reader that encounters a dangling secondary lock follows it to the primary, sees that the primary is committed, and cleans up the secondary lock itself (lazy recovery).

---

## 6. Calvin: Deterministic Ordering

Calvin (Thomson et al., 2012) achieves serializable distributed transactions **without distributed locking** by pre-ordering transactions before execution.

The key insight: if all replicas agree on the **order** of transactions before executing them (using Paxos), and each replica executes them deterministically, all replicas reach the same state without any coordination during execution.

```
                  Input transactions
                         │
               ┌─── Sequencer (Paxos) ───┐
               │                          │
         Replica 1                   Replica 2
      (executes T1,T2,T3...)       (executes T1,T2,T3...)
              │                          │
      (same order = same state)   (same order = same state)
```

**Limitation**: transactions must declare their read and write sets upfront. Any transaction that needs to read a value to determine what it will write (dependent transactions) requires a workaround (pre-declare a read set, re-read during execution).

**Production usage**: FaunaDB, Google F1 (combined with Spanner), academic inspiration for TiDB's upcoming "deterministic transaction" mode.

---

## Debugging

**1. Instrument all saga steps with their saga ID and step number.** When debugging a partial failure, you need to know exactly which saga, which step failed, and what compensations were run. Without this instrumentation, correlating log lines across 4 services for a single failed saga is impractical.

**2. Build a saga state machine that is inspectable.** Store saga state (pending, compensating, completed, failed) in a durable, queryable store. When something goes wrong at 3am, you need to query "show me all sagas in compensating state for more than 5 minutes."

**3. Test compensation paths in CI.** Most teams test the happy path and manually test failure cases. Write automated tests that inject failures at each saga step and verify that all compensations run correctly and idempotently.

**4. For 2PC, monitor the in-doubt transaction count.** Most databases expose this (MySQL: `XA RECOVER`, PostgreSQL: `pg_prepared_xacts`). A non-zero in-doubt transaction count means your coordinator has failed and transactions are blocked. Alert on this.

**5. Use idempotency keys in all TCC Try/Confirm/Cancel endpoints.** The orchestrator may retry any step. A `try` called twice must not create two reservations. A `confirm` called twice must not double-charge. A `cancel` called twice must not fail or corrupt state.

---

## Checkpoint

**Q1.** What is the fundamental flaw of 2PC that 3PC attempts to fix, and why does 3PC still fail under network partitions?

**A1.** 2PC blocks indefinitely if the coordinator crashes after PREPARE but before COMMIT/ABORT — participants are in-doubt and hold locks waiting for the decision. 3PC adds a PRE-COMMIT phase: once a participant receives PRE-COMMIT, it knows the outcome will be COMMIT, so any participant can take over if the coordinator crashes. However, under a network partition (not just crash), the two partitioned groups can each make different decisions: one partition proceeds to COMMIT, the other times out and ABORTs. This violates agreement.

**Q2.** A saga has 4 steps. Step 3 fails. Which compensations run, and in what order?

**A2.** Compensations run in reverse order: C2 (undo step 2), then C1 (undo step 1). Step 3 didn't complete, so C3 is not needed. The order is reversed because C2 may depend on T1 still being in its pre-T2 state.

**Q3.** What is the "dirty read" problem in Sagas and how is it different from ACID isolation?

**A3.** A saga's intermediate state is visible to other transactions between steps — there is no isolation. For example, after T1 (reserve hotel) commits but before T2 (book flight), another transaction can read the hotel reservation and act on it. Under ACID SERIALIZABLE isolation, intermediate states would be invisible. Sagas trade isolation for the ability to span multiple services.

**Q4.** How does Percolator achieve atomicity when committing a transaction that spans multiple Bigtable rows?

**A4.** Percolator designates one row as the "primary" lock. The commit of the primary lock is a single atomic Bigtable row operation (Bigtable guarantees single-row atomicity). After the primary is committed, secondary locks can be cleaned up lazily. If the transaction crashes after committing the primary, any reader that finds a dangling secondary lock checks the primary — sees it's committed — and cleans up the secondary itself. The atomicity guarantee rests on "primary lock committed ↔ transaction committed."

**Q5.** What is the key difference between TCC and 2PC in terms of blocking behavior?

**A5.** In 2PC, prepared participants hold locks and block indefinitely if the coordinator crashes. In TCC, the Try phase creates tentative records with an expiry timestamp. If the coordinator crashes, the tentative records automatically expire and release resources. This bounds the blocking time to the expiry window, preventing indefinite blocking.

---

➡ Next: **Module 07 — Gossip, Failure Detectors, and Membership** — how distributed systems detect and propagate failures without centralized coordination.
