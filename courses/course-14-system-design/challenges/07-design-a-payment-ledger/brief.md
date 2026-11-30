# Design a Payment Ledger (Razorpay/PhonePe-style)

Your on-call phone rings at 2:47 AM. A Razorpay engineer's message: *"We have a P0 — a merchant's account was debited twice for the same UPI payment. The idempotency key was set, but under the network partition retry storm during the NPCI outage, two pods processed the same `payment_id` concurrently. The dedup table and the ledger write are in separate services. The dual-write failed non-atomically."*

This is not a hypothetical. The dual-write problem in payment systems has caused real money loss at real fintech companies. Your task: design a payment ledger that makes it structurally impossible to lose or duplicate money, even under concurrent retries, partial failures, and eventual-consistency fan-out.

## Context

`setup.sh` creates a work directory:

```
~/.kube-dojo-work/07-design-a-payment-ledger/
└── design.md    # fill every required section
```

## The business context

**Scale:** Razorpay processes ~15M transactions/day at peak INR volume (~₹8,000 Cr/day during festival season). PhonePe does ~300M UPI transactions/day. You are designing for the former scale — not Google Pay, not NPCI's full rails.

**INR accounting:** All amounts are stored as **paise** (1 INR = 100 paise, stored as int64). Never use floating point. ₹1,999.00 = 199900 paise. This is non-negotiable: IEEE 754 float arithmetic cannot represent 0.1 exactly and will produce rounding errors in summation.

**UPI webhooks:** NPCI sends `payment.success` and `payment.failure` webhooks to your callback URL. These webhooks **will** be retried — NPCI retries up to 3 times with exponential backoff if your endpoint returns anything other than HTTP 200. Your handler must be idempotent.

## Functional Requirements

1. **Create payment intent** — reserve funds from payer; return a `payment_id`.
2. **Capture payment** — atomically debit payer, credit merchant, record ledger entries.
3. **Refund** — full or partial reversal; creates new ledger entries (never mutates existing ones).
4. **Settlement run** — batch job that nets merchant balances and queues bank transfers.
5. **Balance query** — real-time debit/credit sum for any account.
6. **Reconciliation** — daily audit that proves sum of all ledger entries == 0 (double-entry invariant).
7. **UPI webhook handler** — accept NPCI callbacks, deduplicate, trigger capture or failure.

## Non-Functional Requirements

| Property | Target |
|----------|--------|
| Capture latency (P99) | ≤ 300 ms |
| Availability | 99.99% (< 52 min downtime/year) |
| Idempotency | Exactly-once capture under any retry storm |
| Durability | Zero money loss — no ledger entry may be dropped |
| Audit | Every paise must be traceable to a source ledger entry |
| Consistency model | Strong (linearizable) for balance updates — no eventual consistency on money |

## Capacity Estimation

Starting numbers for your derivation:

| Parameter | Value |
|-----------|-------|
| Transactions/day | 15 000 000 |
| Peak multiplier | 3× during festival season |
| Average transaction payload | 512 bytes |
| Ledger entries per transaction | 2 (debit + credit) |
| Webhook retries | up to 3 per transaction |
| Read:write ratio on balance queries | 10:1 |

Derive: transactions/sec (average and peak), ledger writes/sec, webhook throughput, storage/year for the ledger table, and read QPS on the balance lookup path.

## Mission

Write `design.md` with all six required sections. The design must solve the core problems explicitly: the dual-write problem, exactly-once capture, and the reconciliation invariant.

### Required sections

| Section heading | What a strong answer covers |
|-----------------|-----------------------------|
| `## Requirements` | Functional + non-functional from above; your chosen consistency model and why |
| `## Capacity` | All derived numbers with arithmetic shown; write amplification from ledger entries + webhooks |
| `## API` | Payment intent, capture, refund, balance; idempotency key placement; status codes |
| `## Data Model` | The double-entry ledger schema; paise storage; idempotency table; how exactly-once is enforced at the DB layer |
| `## Idempotency` | The specific mechanism that prevents duplicate captures (transactional outbox? unique constraint? optimistic lock? describe the winning approach) |
| `## Reconciliation` | How you detect discrepancies; the double-entry invariant check; what triggers an alert and what a runbook looks like |

### Key design decision the verifier checks

Your `## Idempotency` section must name at least one of:

- **outbox** — transactional outbox pattern (write event + ledger in same DB transaction; relay publishes to downstream)
- **unique_constraint** — idempotency key stored with a unique constraint so a duplicate insert fails at DB layer
- **optimistic_lock** — version/generation counter on the payment record; second write sees stale version and aborts

Your `## Data Model` section must mention **double_entry** (or "double entry") and **paise**.

## The dual-write problem — the core challenge

The naive implementation does two things:
1. Write ledger entries to `ledger_entries` table.
2. Publish a `payment.captured` event to Kafka.

If step 1 succeeds and step 2 fails (network blip, broker restart), the merchant never gets notified. If step 2 runs first and the process crashes before step 1, money moves but no ledger record exists. Neither failure mode is acceptable.

```
                 Process crash here
                       |
  DB write ────────────●────── Kafka publish
  (ledger)             |       (notification)
                 "which side
                  committed?"
```

Three approaches to solve this:
1. **Outbox table** — write `ledger_entries` + `outbox_events` in one ACID transaction. A relay process polls `outbox_events` and publishes to Kafka, then marks as published. At-least-once delivery; Kafka consumers must be idempotent.
2. **Saga with compensating transaction** — distributed transaction across two services; on failure, run compensating writes. Complex, but decouples services.
3. **Event sourcing** — the ledger IS the event log; Kafka IS the source of truth; balance = fold over event stream. Elegant but high operational complexity.

For a payments ledger, **approach 1 (outbox)** is the standard because it uses a single ACID boundary at the DB layer.

## Architecture sketch

```
  UPI/NPCI                 Merchant App
     |                          |
     v                          v
  Webhook Handler          Payment API
  (idempotency filter)     (create_intent, capture, refund)
     |                          |
     +----------+---------------+
                |
         ┌──────┴──────┐
         │  Payment     │
         │  Service     │
         │  (stateless) │
         └──────┬───────┘
                │  ACID transaction
                v
         ┌────────────────────────────────┐
         │  PostgreSQL (primary)          │
         │  ├── payments (intent state)   │
         │  ├── ledger_entries            │
         │  ├── idempotency_keys          │
         │  └── outbox_events             │
         └────────────┬───────────────────┘
                      │  streaming replication
                      v
              Read replica (balance queries)
                      │
                      │  outbox relay
                      v
                  Kafka cluster
                      │
           ┌──────────┴──────────┐
           v                     v
     Notification Service   Settlement Service
     (merchant webhooks)    (netting + bank transfer)
```

## Why this is an interview-defining question

At the SDE-2 level, an interviewer expects: a correct data model and a reasonable scaling approach.

At SDE-3 / Staff level, they expect you to:
1. Identify the dual-write problem without being prompted.
2. Know that "idempotency key in a header" is not sufficient — the dedup must be **inside the same ACID transaction as the ledger write**.
3. Know that paise storage is non-negotiable and explain WHY (float rounding, not just "best practice").
4. Sketch the outbox pattern including the relay loop and explain why the relay must be at-least-once and consumers idempotent.
5. Describe the reconciliation invariant: sum of all `amount` values in `ledger_entries` where `entry_type = DEBIT` must equal sum where `entry_type = CREDIT` to the paise.

## Verify

```bash
bash courses/course-14-system-design/challenges/07-design-a-payment-ledger/verify.sh
```

All six sections present + idempotency mechanism named + double-entry and paise mentioned → flag printed.
