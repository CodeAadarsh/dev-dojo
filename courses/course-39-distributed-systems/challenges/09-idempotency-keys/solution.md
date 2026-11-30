# Solution: Idempotency Keys

## Complete Implementation

```python
def charge(self, idempotency_key, card_token, amount_cents):
    # Atomic check-and-set under the store's lock
    with self.store._lock:
        existing = self.store._store.get(idempotency_key)
        if existing is not None:
            return PaymentResult(
                charge_id=existing.charge_id,
                amount_cents=existing.amount_cents,
                was_duplicate=True,
            )
        # First call: generate charge and store atomically
        charge_id = self._next_charge_id()
        result = PaymentResult(
            charge_id=charge_id,
            amount_cents=amount_cents,
            was_duplicate=False,
        )
        # Record side effect while holding the lock (prevents double-charge)
        self.ledger.record_charge(charge_id, amount_cents)
        self.store._store[idempotency_key] = result
        return result
```

## Why We Hold the Lock During `record_charge`

The critical invariant: if two threads both pass the "not found" check, only one should create a ledger entry. By holding the store's lock during `record_charge` AND the store write, we ensure:
1. Thread 1 acquires lock, checks (not found), charges, stores result, releases lock
2. Thread 2 acquires lock, checks (found), returns stored result, releases lock

Thread 2 never reaches `record_charge`. The lock around the entire check-charge-store sequence is the safety mechanism.

## Production Pitfalls

1. **Lock contention at scale**: holding one global lock for all keys serializes ALL payment requests. In production, shard by `hash(idempotency_key) % N_SHARDS`, with one lock per shard. This reduces contention by N_SHARDS×.

2. **Database-backed idempotency**: in production, the idempotency store is a database table with a UNIQUE constraint on `idempotency_key`. The database's row-level lock enforces atomicity; no application-level lock is needed. The pattern: `INSERT INTO idempotency_keys ... ON CONFLICT (key) DO NOTHING`, then `SELECT` to retrieve the existing result.

3. **TTL for idempotency keys**: keys must expire eventually. Stripe uses 24 hours. If a key expires and the client retries more than 24 hours later, it's treated as a new request. This is usually acceptable but must be communicated clearly in API docs.

4. **The check-then-act TOCTOU across machines**: in a multi-process (multi-pod) deployment, the in-memory lock is insufficient. Two processes can both pass the check before either completes the store. Only a database-level UNIQUE constraint (or Redis `SET NX`) provides distributed atomicity.
