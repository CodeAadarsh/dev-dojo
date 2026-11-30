#!/usr/bin/env bash
# verify.sh — verifier for challenge 07-saga-choreography
set -uo pipefail

WORK="$HOME/.kube-dojo-work/course-39/07-saga-choreography"
FLAG='KUBE{saga_compensation_rollback_on_failure}'

fail() { echo "FAIL: $1"; exit 1; }

[ -d "$WORK" ] || fail "work directory missing — run setup.sh first"
[ -f "$WORK/saga.py" ] || fail "saga.py not found"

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

cat > "$HIDDEN_DIR/test_hidden_saga.py" << 'PYEOF'
import sys, os
sys.path.insert(0, os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
from saga import SagaOrchestrator, BookingRequest, BookingState
from services import HotelService, FlightService, CarService, PaymentService


def req(bid):
    return BookingRequest(bid, "room1", "FL100", "suv", "tok", 10000)


def orch(fail_at=None):
    return SagaOrchestrator(
        HotelService(fail_at), FlightService(fail_at),
        CarService(fail_at), PaymentService(fail_at))


def test_fail_step3_compensates_flight_then_hotel():
    o = orch(fail_at=3)
    s = BookingState()
    r = o.book(s, req("B003"))
    assert not r.success
    actions = [c.action for c in s.compensations]
    assert "cancel_car" not in actions, "Car step failed — no car compensation needed"
    assert "cancel_flight" in actions
    assert "cancel_hotel" in actions
    assert actions.index("cancel_flight") < actions.index("cancel_hotel"), \
        "Flight must be compensated before hotel (reverse order)"


def test_idempotent_compensations():
    hotel = HotelService()
    flight = FlightService(fail_at=2)
    car = CarService()
    payment = PaymentService()
    o = SagaOrchestrator(hotel, flight, car, payment)
    s = BookingState()
    o.book(s, req("B_idem"))
    # Manually run hotel compensation a second time — must not error
    hotel.cancel(s.hotel_reservation_id)
    # cancelled set should still have only one entry
    assert s.hotel_reservation_id in hotel.cancelled


def test_all_compensations_recorded_on_step4_fail():
    o = orch(fail_at=4)
    s = BookingState()
    r = o.book(s, req("B_all"))
    assert not r.success
    actions = [c.action for c in s.compensations]
    assert "cancel_car" in actions
    assert "cancel_flight" in actions
    assert "cancel_hotel" in actions
    assert s.failed
    assert s.failed_step == 4


def test_state_consistent_after_success():
    o = orch()
    s = BookingState()
    r = o.book(s, req("B_ok"))
    assert r.success
    assert s.success
    assert not s.failed
    assert s.payment_charge_id is not None
    assert len(s.compensations) == 0
PYEOF

if $PYTEST tests/ "$HIDDEN_DIR/" -q 2>&1; then
    echo
    echo "Saga orchestrator verified. Flag:"
    echo
    echo "    $FLAG"
else
    fail "tests failed — fix saga.py and retry"
fi
