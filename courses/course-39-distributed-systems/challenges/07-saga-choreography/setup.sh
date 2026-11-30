#!/usr/bin/env bash
# setup.sh — plants the saga orchestrator challenge
set -euo pipefail

WORK="$HOME/.kube-dojo-work/course-39/07-saga-choreography"
mkdir -p "$WORK/tests"

if [ ! -f "$WORK/saga.py" ]; then
cat > "$WORK/saga.py" << 'PYEOF'
# saga.py — 4-step booking saga with compensations
from dataclasses import dataclass, field
from typing import Optional, List, Callable


class StepFailed(Exception):
    """Raised by a service when a step fails. Message describes the failure."""
    def __init__(self, step: int, reason: str):
        super().__init__(reason)
        self.step = step
        self.reason = reason


@dataclass
class BookingRequest:
    booking_id: str
    hotel_room: str
    flight_num: str
    car_type: str
    card_token: str
    amount_cents: int


@dataclass
class CompensationRecord:
    step: int
    action: str    # e.g. "cancel_hotel", "cancel_flight", "cancel_car", "refund_payment"
    success: bool


@dataclass
class BookingState:
    hotel_reservation_id: Optional[str] = None
    flight_ticket_id: Optional[str] = None
    car_hold_id: Optional[str] = None
    payment_charge_id: Optional[str] = None
    compensations: List[CompensationRecord] = field(default_factory=list)
    success: bool = False
    failed: bool = False
    failed_step: Optional[int] = None


@dataclass
class SagaResult:
    success: bool
    failed_step: Optional[int]
    state: BookingState


class SagaOrchestrator:
    """
    Orchestrates the 4-step booking saga.

    Each service has the following interface:
      hotel_svc.reserve(room: str, booking_id: str) -> str (reservation_id)
      hotel_svc.cancel(reservation_id: str) -> None   (idempotent)

      flight_svc.book(flight_num: str, booking_id: str) -> str (ticket_id)
      flight_svc.cancel(ticket_id: str) -> None

      car_svc.hold(car_type: str, booking_id: str) -> str (hold_id)
      car_svc.release(hold_id: str) -> None

      payment_svc.charge(card_token: str, amount_cents: int, booking_id: str) -> str (charge_id)
      payment_svc.refund(charge_id: str) -> None
    """

    def __init__(self, hotel_svc, flight_svc, car_svc, payment_svc):
        self.hotel = hotel_svc
        self.flight = flight_svc
        self.car = car_svc
        self.payment = payment_svc

    def book(self, state: BookingState, req: BookingRequest) -> SagaResult:
        """
        Execute the 4-step booking saga.

        Steps:
          1. hotel.reserve(req.hotel_room, req.booking_id) → state.hotel_reservation_id
          2. flight.book(req.flight_num, req.booking_id)   → state.flight_ticket_id
          3. car.hold(req.car_type, req.booking_id)        → state.car_hold_id
          4. payment.charge(req.card_token, req.amount_cents, req.booking_id)
                                                           → state.payment_charge_id

        On failure at step N:
          - Run compensations in REVERSE order for steps 1..N-1 that succeeded
          - Record each compensation in state.compensations
          - Set state.failed=True, state.failed_step=N
          - Return SagaResult(success=False, failed_step=N, state=state)

        On success:
          - Set state.success=True
          - Return SagaResult(success=True, failed_step=None, state=state)

        Compensations (what to call for each step):
          Step 1 (hotel): hotel.cancel(state.hotel_reservation_id)
          Step 2 (flight): flight.cancel(state.flight_ticket_id)
          Step 3 (car): car.release(state.car_hold_id)
          Step 4 (payment): payment.refund(state.payment_charge_id)
        """
        raise NotImplementedError("implement book()")
PYEOF
fi

# ── service stubs ─────────────────────────────────────────────────────────────
cat > "$WORK/services.py" << 'PYEOF'
# services.py — in-memory service stubs for testing
from saga import StepFailed


class HotelService:
    def __init__(self, fail_at: int = None):
        self.reservations = {}
        self.cancelled = set()
        self.fail_at = fail_at
        self._call_count = 0

    def reserve(self, room: str, booking_id: str) -> str:
        self._call_count += 1
        if self.fail_at == 1:
            raise StepFailed(1, "hotel fully booked")
        rid = f"hotel:{booking_id}"
        self.reservations[rid] = room
        return rid

    def cancel(self, reservation_id: str) -> None:
        # Idempotent: cancelling twice is a no-op
        self.cancelled.add(reservation_id)
        self.reservations.pop(reservation_id, None)


class FlightService:
    def __init__(self, fail_at: int = None):
        self.tickets = {}
        self.cancelled = set()
        self.fail_at = fail_at

    def book(self, flight_num: str, booking_id: str) -> str:
        if self.fail_at == 2:
            raise StepFailed(2, "flight sold out")
        tid = f"flight:{booking_id}"
        self.tickets[tid] = flight_num
        return tid

    def cancel(self, ticket_id: str) -> None:
        self.cancelled.add(ticket_id)
        self.tickets.pop(ticket_id, None)


class CarService:
    def __init__(self, fail_at: int = None):
        self.holds = {}
        self.released = set()
        self.fail_at = fail_at

    def hold(self, car_type: str, booking_id: str) -> str:
        if self.fail_at == 3:
            raise StepFailed(3, "no cars available")
        hid = f"car:{booking_id}"
        self.holds[hid] = car_type
        return hid

    def release(self, hold_id: str) -> None:
        self.released.add(hold_id)
        self.holds.pop(hold_id, None)


class PaymentService:
    def __init__(self, fail_at: int = None):
        self.charges = {}
        self.refunds = set()
        self.fail_at = fail_at

    def charge(self, card_token: str, amount_cents: int, booking_id: str) -> str:
        if self.fail_at == 4:
            raise StepFailed(4, "card declined")
        cid = f"charge:{booking_id}"
        self.charges[cid] = amount_cents
        return cid

    def refund(self, charge_id: str) -> None:
        self.refunds.add(charge_id)
        self.charges.pop(charge_id, None)
PYEOF

cat > "$WORK/tests/__init__.py" << 'PYEOF'
PYEOF

cat > "$WORK/tests/test_saga.py" << 'PYEOF'
import sys, os
sys.path.insert(0, os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
import pytest
from saga import SagaOrchestrator, BookingRequest, BookingState
from services import HotelService, FlightService, CarService, PaymentService


def make_request(booking_id="B001"):
    return BookingRequest(
        booking_id=booking_id,
        hotel_room="deluxe-101",
        flight_num="AI-202",
        car_type="sedan",
        card_token="tok_visa",
        amount_cents=50000,
    )


def make_orchestrator(fail_at=None):
    return SagaOrchestrator(
        HotelService(fail_at),
        FlightService(fail_at),
        CarService(fail_at),
        PaymentService(fail_at),
    )


def test_happy_path():
    orch = make_orchestrator()
    state = BookingState()
    result = orch.book(state, make_request())
    assert result.success
    assert state.hotel_reservation_id is not None
    assert state.flight_ticket_id is not None
    assert state.car_hold_id is not None
    assert state.payment_charge_id is not None
    assert len(state.compensations) == 0


def test_fail_step1_no_compensations():
    orch = make_orchestrator(fail_at=1)
    state = BookingState()
    result = orch.book(state, make_request())
    assert not result.success
    assert result.failed_step == 1
    assert len(state.compensations) == 0


def test_fail_step2_compensates_hotel():
    orch = make_orchestrator(fail_at=2)
    state = BookingState()
    result = orch.book(state, make_request("B002"))
    assert not result.success
    assert result.failed_step == 2
    comp_actions = [c.action for c in state.compensations]
    assert "cancel_hotel" in comp_actions
    assert "cancel_flight" not in comp_actions
    assert "cancel_car" not in comp_actions


def test_fail_step4_compensates_all_in_reverse():
    orch = make_orchestrator(fail_at=4)
    state = BookingState()
    result = orch.book(state, make_request("B004"))
    assert not result.success
    comp_actions = [c.action for c in state.compensations]
    # Reverse order: car first, then flight, then hotel
    assert comp_actions.index("cancel_car") < comp_actions.index("cancel_flight")
    assert comp_actions.index("cancel_flight") < comp_actions.index("cancel_hotel")
PYEOF

echo
echo "Work directory : $WORK"
echo "Task           : implement book() in saga.py"
echo
echo "Quick start    : cd $WORK && python3 -m venv .venv && . .venv/bin/activate && pip install pytest"
echo "Run tests      : .venv/bin/pytest tests/ -v"
echo "Verify + flag  : bash courses/course-39-distributed-systems/challenges/07-saga-choreography/verify.sh"
