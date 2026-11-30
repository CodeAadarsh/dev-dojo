# Solution — Design a Payment Ledger

The flag is `KUBE{double_entry_never_loses_money}`.

---

## Capacity (derived)

```
Transactions/day      = 15 000 000
Avg transactions/sec  = 15 000 000 / 86 400       =   173.6  tps
Peak (3×)             = 173.6 × 3                 =   520.8  tps
Ledger writes/sec     = 520.8 × 2 entries          = 1 041.6 writes/sec
Webhook retries       = 520.8 × 3                 = 1 562   webhook calls/sec (peak)

Payload per ledger row  = ~200 bytes (all columns)
Storage/day             = 15 000 000 × 2 × 200    =    6 GB/day
Storage/year            = 6 × 365                 = 2 190 GB/year (~2.1 TB raw, ×3 for replication = ~6.3 TB)

Balance read QPS        = 520.8 × 10              = 5 208  reads/sec at peak
```

INR volume at ₹8 000 Cr/day = 8 × 10^10 paise/day. int64 max = 9.2 × 10^18, so paise fits comfortably in int64 even for cumulative sums.

---

## API

```
POST   /v1/payments
  Body:  { payer_account_id, merchant_account_id, amount_paise: int64, currency: "INR",
           idempotency_key: uuid, description }
  → 201 { payment_id: uuid, status: "PENDING", amount_paise, created_at }

POST   /v1/payments/{payment_id}/capture
  Header: Idempotency-Key: <client_uuid>
  Body:  { amount_paise: int64 }  // partial capture allowed
  → 200 { payment_id, status: "CAPTURED", ledger_entry_ids: [...] }
  → 409 if already captured (idempotent — returns same 200 on exact duplicate)

POST   /v1/payments/{payment_id}/refund
  Header: Idempotency-Key: <client_uuid>
  Body:  { amount_paise: int64, reason }
  → 200 { refund_id, status: "REFUNDED", ledger_entry_ids: [...] }

GET    /v1/accounts/{account_id}/balance
  → 200 { account_id, balance_paise: int64, as_of: timestamp }

POST   /v1/webhooks/upi
  Body:  NPCI UPI callback payload
  → 200 always (even on duplicate) — idempotency filter inside
```

**Status codes:** 409 is returned on a true conflict (different amounts for the same idempotency_key). The same request repeated exactly returns 200 with the original response (idempotent replay).

---

## Data Model

```sql
-- All monetary amounts: int64 paise. NEVER NUMERIC/DECIMAL (use int64 for exact arithmetic).
-- NEVER float (0.1 + 0.2 ≠ 0.3 in IEEE 754).

CREATE TABLE payments (
    payment_id          UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    payer_account_id    UUID NOT NULL,
    merchant_account_id UUID NOT NULL,
    amount_paise        BIGINT NOT NULL CHECK (amount_paise > 0),
    currency            CHAR(3) NOT NULL DEFAULT 'INR',
    status              TEXT NOT NULL CHECK (status IN ('PENDING','CAPTURED','REFUNDED','FAILED')),
    idempotency_key     UUID NOT NULL,
    created_at          TIMESTAMPTZ NOT NULL DEFAULT now(),
    updated_at          TIMESTAMPTZ NOT NULL DEFAULT now(),
    version             INT NOT NULL DEFAULT 0  -- for optimistic locking
);
CREATE UNIQUE INDEX ON payments(idempotency_key);

-- Double-entry ledger: every transaction produces exactly 2 rows.
-- Invariant: SUM(amount_paise WHERE entry_type='DEBIT') = SUM(amount_paise WHERE entry_type='CREDIT')
-- which means: SUM(signed_amount_paise) = 0 when debits are negative.
CREATE TABLE ledger_entries (
    entry_id        UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    payment_id      UUID NOT NULL REFERENCES payments(payment_id),
    account_id      UUID NOT NULL,
    entry_type      TEXT NOT NULL CHECK (entry_type IN ('DEBIT','CREDIT')),
    amount_paise    BIGINT NOT NULL CHECK (amount_paise > 0),
    balance_after   BIGINT NOT NULL,  -- denormalized for fast balance queries; kept consistent via trigger
    created_at      TIMESTAMPTZ NOT NULL DEFAULT now()
);
CREATE INDEX ON ledger_entries(account_id, created_at DESC);
CREATE INDEX ON ledger_entries(payment_id);

-- Idempotency store: exactly-once capture at the DB layer
CREATE TABLE idempotency_keys (
    idempotency_key UUID PRIMARY KEY,
    payment_id      UUID NOT NULL,
    response_body   JSONB,            -- cached response for replays
    created_at      TIMESTAMPTZ NOT NULL DEFAULT now()
);

-- Transactional outbox: written in the SAME transaction as ledger_entries
CREATE TABLE outbox_events (
    event_id    UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    event_type  TEXT NOT NULL,  -- 'payment.captured', 'payment.refunded', etc.
    payload     JSONB NOT NULL,
    published   BOOLEAN NOT NULL DEFAULT false,
    created_at  TIMESTAMPTZ NOT NULL DEFAULT now()
);
CREATE INDEX ON outbox_events(published, created_at) WHERE NOT published;
```

**Why paise?** ₹1 999.99 = 199 999 paise. `199999 + 1 = 200000` is exact. In float64, `1999.99 + 0.01` may produce `2000.0000000000002`. At 15M transactions/day, even a 1-paise rounding error per transaction accumulates to ₹1.5 lakh/day in unexplained discrepancies.

---

## Idempotency — the outbox pattern

The winning mechanism is the **transactional outbox**.

### Why header-only idempotency keys fail

A naive implementation:
```
1. Check idempotency_keys table — if exists, return cached response (OK)
2. Write to ledger_entries
3. Publish to Kafka
```

Steps 2 and 3 are a dual-write. If the process crashes after step 2 and before step 3, the merchant's settlement service never receives the `payment.captured` event. The ledger is correct but downstream is inconsistent. Worse: if Kafka times out during step 3, the common retry path re-executes step 2 — and without a DB-level unique constraint, the second execution may succeed and double-debit the payer.

### The outbox solution

```
BEGIN TRANSACTION:
  1. INSERT INTO idempotency_keys (key, payment_id) ON CONFLICT DO NOTHING
     → if 0 rows affected: return cached response from idempotency_keys.response_body (replay)
  2. INSERT INTO ledger_entries (DEBIT row for payer)
  3. INSERT INTO ledger_entries (CREDIT row for merchant)
  4. INSERT INTO outbox_events (event_type='payment.captured', payload={...})
  5. UPDATE payments SET status='CAPTURED', version=version+1 WHERE payment_id=? AND version=N
     → if 0 rows affected: concurrent capture in flight — ROLLBACK and return 409
COMMIT
```

The relay process:
```
loop:
  SELECT * FROM outbox_events WHERE NOT published ORDER BY created_at LIMIT 100
  for each event:
    publish to Kafka (at-least-once)
    UPDATE outbox_events SET published=true WHERE event_id=?
  sleep 100ms
```

Kafka consumers must be idempotent — they will occasionally receive the same `payment.captured` event twice (at-least-once delivery from outbox relay). They handle this with their own idempotency_keys lookup.

### UPI webhook handler

NPCI retries webhooks up to 3× with 30s backoff. The handler must:
```
1. Extract upi_transaction_ref from NPCI payload
2. SELECT FROM webhook_dedup WHERE ref = upi_transaction_ref → if exists, return 200 immediately
3. INSERT INTO webhook_dedup (upi_transaction_ref, received_at)
4. Enqueue to internal queue for async capture
5. Return HTTP 200 to NPCI
```

Steps 2–3 must be atomic (use INSERT ... ON CONFLICT DO NOTHING with checking affected rows).

---

## Reconciliation

```sql
-- Daily reconciliation query (run at midnight IST):
WITH reconciliation AS (
  SELECT
    SUM(CASE WHEN entry_type = 'DEBIT'  THEN amount_paise ELSE 0 END) AS total_debits,
    SUM(CASE WHEN entry_type = 'CREDIT' THEN amount_paise ELSE 0 END) AS total_credits,
    COUNT(*) AS entry_count
  FROM ledger_entries
  WHERE created_at >= current_date AND created_at < current_date + INTERVAL '1 day'
)
SELECT
  total_debits,
  total_credits,
  total_debits - total_credits AS discrepancy_paise,
  CASE WHEN total_debits = total_credits THEN 'BALANCED' ELSE 'DISCREPANCY' END AS status
FROM reconciliation;
```

**Alert threshold:** Any `discrepancy_paise != 0` pages the on-call. There is no acceptable tolerance — payments are exact.

**Runbook for discrepancy:**
1. Query `ledger_entries` where `payment_id` has only one entry (missing debit or credit pair).
2. Cross-reference `outbox_events` for the orphaned `payment_id` — did the outbox relay fail?
3. Check `idempotency_keys` for duplicate entries pointing to the same payment.
4. Inspect application logs for the timestamp range of the discrepancy.
5. Issue a compensating ledger entry after sign-off from finance and engineering leads.

---

## Failure modes

| Scenario | Consequence | Protection |
|----------|-------------|------------|
| Outbox relay crashes mid-publish | Kafka consumer never sees event; payment correct in DB | Relay auto-restarts; processes same batch on restart (at-least-once) |
| Two pods capture same payment concurrently | Optimistic lock (version column) causes one to get 0-row-update and rollback | 409 returned to second caller; first capture wins |
| DB primary fails mid-transaction | ACID rollback; no partial write | PostgreSQL WAL + PITR; standby promotion < 30s |
| NPCI sends duplicate webhook | Webhook dedup table rejects; 200 returned | INSERT ON CONFLICT; relay skips duplicate |
| Application writes float to amount column | Schema enforces BIGINT; query fails at driver level | Column type constraint |

---

## What a staff engineer pushes back on

1. **"Can't we use Cassandra for the ledger to get better write throughput?"** — No. Cassandra's eventual consistency means two concurrent reads can both see the pre-deduction balance and both succeed, creating money from nothing (the double-spend problem). Payments require linearizable consistency. PostgreSQL streaming replication to a read replica covers the read scale.

2. **"We'll just use two-phase commit across the DB and Kafka."** — 2PC with an external coordinator (XA transactions) is fragile, slow, and not supported by most cloud Kafka offerings. The outbox pattern is strictly superior: it uses the DB's existing ACID guarantee rather than adding a new distributed protocol.

3. **"The settlement batch runs nightly — why do we need real-time balance queries?"** — Balance queries are on the hot path of payment intent creation: before creating an intent, you check the payer's balance to reject underfunded payments early. At 520 tps peak, this is 5 200 read QPS. Use the read replica with a TTL-less balance cache (invalidate on every debit/credit, not on expiry).

4. **"Let's store amounts in DECIMAL(12,2)."** — Better than float, but integer paise is still preferred because integer arithmetic is commutative and associative in every language and DB, while DECIMAL can produce implementation-defined rounding depending on the driver. For cross-system reconciliation (DB → data warehouse → finance system), integer paise is the universal lingua franca.
