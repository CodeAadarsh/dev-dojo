# Challenge 09 — Idempotency Keys: Exactly-One Side Effect

Stripe's payment API has processed billions of requests since 2013. Its most important reliability feature: idempotency keys. A client includes a unique UUID with every payment request. If the network drops after Stripe processes the payment but before returning the response, the client retries with the same UUID. Stripe returns the original response without charging the card twice.

Your task is simpler: implement a payment endpoint that guarantees exactly one ledger entry per idempotency key, even under 1000 concurrent replays.

## Mission

Implement `IdempotentPaymentService.charge()` in `payment.py`. The service must:

1. Return the same `PaymentResult` for any replay of the same `idempotency_key`
2. Create exactly **one** ledger entry in `PaymentLedger` per unique key
3. Handle 100 concurrent threads replaying the same key → still one ledger entry

### What `verify.sh` checks

1. Single charge creates one ledger entry
2. 1000 replays of the same key create exactly 1 ledger entry with correct amount
3. 100 concurrent threads all get the same charge_id
4. Different keys create different charges (not over-deduplicated)
5. `was_duplicate=True` on all replays after the first

## Setup

```bash
bash courses/course-39-distributed-systems/challenges/09-idempotency-keys/setup.sh
cd ~/.kube-dojo-work/course-39/09-idempotency-keys
python3 -m venv .venv && . .venv/bin/activate && pip install pytest
.venv/bin/pytest tests/ -v
```

## Why This Is Hard Under Concurrency

The naive implementation (check → process → store) has a **TOCTOU** (time-of-check-time-of-use) race condition:

```
Thread 1: check("key") → not found
Thread 2: check("key") → not found
Thread 1: generate charge, record in ledger
Thread 2: generate charge, record in ledger  ← DOUBLE CHARGE
Thread 1: store("key" → result)
Thread 2: store("key" → result)  ← second store overwrites first
```

The fix: use the `InMemoryIdempotencyStore`'s lock to make check-and-set atomic.
