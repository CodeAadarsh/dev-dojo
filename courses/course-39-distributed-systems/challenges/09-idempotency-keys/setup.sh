#!/usr/bin/env bash
# setup.sh — plants the idempotency keys challenge
set -euo pipefail

WORK="$HOME/.kube-dojo-work/course-39/09-idempotency-keys"
mkdir -p "$WORK/tests"

if [ ! -f "$WORK/payment.py" ]; then
cat > "$WORK/payment.py" << 'PYEOF'
# payment.py — idempotent payment endpoint backed by in-memory store
import threading
from dataclasses import dataclass
from typing import Optional, Dict


@dataclass
class PaymentResult:
    charge_id: str
    amount_cents: int
    was_duplicate: bool  # True if this was a replay (idempotent return)


class InMemoryIdempotencyStore:
    """
    Thread-safe in-memory store for idempotency keys.
    Keys expire after ttl_seconds (default: 86400 = 24h).
    For testing, ttl is effectively infinite.
    """
    def __init__(self):
        self._lock = threading.Lock()
        self._store: Dict[str, PaymentResult] = {}

    def get(self, key: str) -> Optional[PaymentResult]:
        with self._lock:
            return self._store.get(key)

    def set(self, key: str, result: PaymentResult) -> None:
        with self._lock:
            self._store[key] = result

    def size(self) -> int:
        with self._lock:
            return len(self._store)


class PaymentLedger:
    """
    Tracks actual payment side effects (debits).
    In production this would be a database table.
    """
    def __init__(self):
        self._lock = threading.Lock()
        self._charges: list = []

    def record_charge(self, charge_id: str, amount_cents: int) -> None:
        with self._lock:
            self._charges.append({"charge_id": charge_id, "amount": amount_cents})

    def total_charges(self) -> int:
        with self._lock:
            return len(self._charges)

    def total_amount(self) -> int:
        with self._lock:
            return sum(c["amount"] for c in self._charges)


class IdempotentPaymentService:
    """
    A payment service that guarantees exactly one side effect per idempotency key.

    Usage:
        result = service.charge(
            idempotency_key="uuid-from-client",
            card_token="tok_visa",
            amount_cents=10000,
        )
        # Calling again with the same idempotency_key returns the same result
        # without creating a new charge.
    """

    def __init__(self, store: InMemoryIdempotencyStore, ledger: PaymentLedger):
        self.store = store
        self.ledger = ledger
        self._charge_counter = 0
        self._counter_lock = threading.Lock()

    def _next_charge_id(self) -> str:
        with self._counter_lock:
            self._charge_counter += 1
            return f"ch_{self._charge_counter:06d}"

    def charge(
        self,
        idempotency_key: str,
        card_token: str,
        amount_cents: int,
    ) -> PaymentResult:
        """
        Charge the card for amount_cents.

        MUST be idempotent: calling with the same idempotency_key multiple times
        MUST return the same PaymentResult and MUST NOT create multiple ledger entries.

        Steps:
          1. Check store for idempotency_key. If found, return stored result with was_duplicate=True.
          2. If not found:
             a. Generate a new charge_id
             b. Record the charge in the ledger
             c. Store (idempotency_key → PaymentResult) in the store
             d. Return the new PaymentResult with was_duplicate=False
        """
        raise NotImplementedError("implement charge()")
PYEOF
fi

cat > "$WORK/tests/__init__.py" << 'PYEOF'
PYEOF

cat > "$WORK/tests/test_idempotency.py" << 'PYEOF'
import sys, os
sys.path.insert(0, os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
import threading
import pytest
from payment import (
    IdempotentPaymentService, InMemoryIdempotencyStore, PaymentLedger
)


def make_service():
    store = InMemoryIdempotencyStore()
    ledger = PaymentLedger()
    return IdempotentPaymentService(store, ledger), store, ledger


def test_single_charge():
    svc, store, ledger = make_service()
    result = svc.charge("key-001", "tok_visa", 1000)
    assert result.charge_id.startswith("ch_")
    assert result.amount_cents == 1000
    assert not result.was_duplicate
    assert ledger.total_charges() == 1


def test_replay_returns_same_result():
    svc, store, ledger = make_service()
    r1 = svc.charge("key-002", "tok_visa", 2000)
    r2 = svc.charge("key-002", "tok_visa", 2000)
    assert r1.charge_id == r2.charge_id
    assert r2.was_duplicate
    assert ledger.total_charges() == 1   # only ONE charge in ledger


def test_1000_replays_one_side_effect():
    svc, store, ledger = make_service()
    for _ in range(1000):
        svc.charge("key-stress", "tok_visa", 500)
    assert ledger.total_charges() == 1
    assert ledger.total_amount() == 500


def test_different_keys_different_charges():
    svc, store, ledger = make_service()
    for i in range(10):
        svc.charge(f"key-{i}", "tok_visa", 100)
    assert ledger.total_charges() == 10


def test_concurrent_replays():
    svc, store, ledger = make_service()
    results = []
    lock = threading.Lock()

    def call():
        r = svc.charge("concurrent-key", "tok_visa", 300)
        with lock:
            results.append(r)

    threads = [threading.Thread(target=call) for _ in range(100)]
    for t in threads:
        t.start()
    for t in threads:
        t.join()

    # Exactly one charge, all results have the same charge_id
    assert ledger.total_charges() == 1
    charge_ids = {r.charge_id for r in results}
    assert len(charge_ids) == 1
PYEOF

echo
echo "Work directory : $WORK"
echo "Task           : implement charge() in payment.py"
echo
echo "Quick start    : cd $WORK && python3 -m venv .venv && . .venv/bin/activate && pip install pytest"
echo "Run tests      : .venv/bin/pytest tests/ -v"
echo "Verify + flag  : bash courses/course-39-distributed-systems/challenges/09-idempotency-keys/verify.sh"
