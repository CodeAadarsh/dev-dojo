#!/usr/bin/env bash
# verify.sh — verifier for challenge 09-idempotency-keys
set -uo pipefail

WORK="$HOME/.kube-dojo-work/course-39/09-idempotency-keys"
FLAG='KUBE{idempotency_key_exactly_one_side_effect}'

fail() { echo "FAIL: $1"; exit 1; }

[ -d "$WORK" ] || fail "work directory missing — run setup.sh first"
[ -f "$WORK/payment.py" ] || fail "payment.py not found"

cd "$WORK"

if [ -f ".venv/bin/pytest" ]; then
    PYTEST=".venv/bin/pytest"
elif command -v pytest >/dev/null 2>&1; then
    PYTEST="pytest"
else
    fail "pytest not found — pip install pytest"
fi

HIDDEN_DIR="$WORK/.hidden_tests"
mkdir -p "$HIDDEN_DIR"

cat > "$HIDDEN_DIR/__init__.py" << 'PYEOF'
PYEOF

cat > "$HIDDEN_DIR/test_hidden_idempotency.py" << 'PYEOF'
import sys, os, threading
sys.path.insert(0, os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
from payment import IdempotentPaymentService, InMemoryIdempotencyStore, PaymentLedger


def make_service():
    store = InMemoryIdempotencyStore()
    ledger = PaymentLedger()
    return IdempotentPaymentService(store, ledger), store, ledger


def test_stress_1000_concurrent_threads():
    svc, store, ledger = make_service()
    barrier = threading.Barrier(200)
    results = []
    rlock = threading.Lock()

    def call():
        barrier.wait()  # all threads start at the same time
        r = svc.charge("stress-concurrent", "tok", 999)
        with rlock:
            results.append(r)

    threads = [threading.Thread(target=call) for _ in range(200)]
    for t in threads:
        t.start()
    for t in threads:
        t.join()

    assert ledger.total_charges() == 1, \
        f"Expected 1 ledger entry under concurrent load, got {ledger.total_charges()}"
    charge_ids = {r.charge_id for r in results}
    assert len(charge_ids) == 1, f"All 200 threads must get same charge_id"


def test_first_call_not_duplicate():
    svc, store, ledger = make_service()
    r = svc.charge("first-call", "tok", 100)
    assert not r.was_duplicate, "First call must not be marked as duplicate"


def test_subsequent_calls_are_duplicate():
    svc, store, ledger = make_service()
    svc.charge("dup-test", "tok", 100)
    for _ in range(5):
        r = svc.charge("dup-test", "tok", 100)
        assert r.was_duplicate, "Subsequent calls must be marked as duplicate"
PYEOF

if $PYTEST tests/ "$HIDDEN_DIR/" -q 2>&1; then
    echo
    echo "Idempotency key implementation verified. Flag:"
    echo
    echo "    $FLAG"
else
    fail "tests failed — fix payment.py and retry"
fi
