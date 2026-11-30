# Challenge 07 — Saga Choreography: 4-Step Booking with Compensations

A travel booking platform processes ~50,000 reservations per day. Each booking is a 4-step saga:
1. Reserve hotel room (holds the room for 10 minutes)
2. Book flight (creates a provisional ticket)
3. Rent car (places a hold on the car)
4. Charge payment card (final debit)

In 2022 this platform had an incident where step 4 failed but steps 1-3 had already completed. The compensations ran but had a bug: they ran in the wrong order (payment failure compensation ran before hotel cancel). Since the payment failure also deducted a partial hold fee from the card, customers ended up with no booking but a partial charge on their card. After that incident, the team rewrote the saga with explicit compensation ordering and idempotent compensation calls.

You're implementing the new version.

## Mission

Implement `SagaOrchestrator` in `saga.py`. The verifier injects failures at every possible step and verifies compensation correctness.

### What `verify.sh` checks

1. Happy path: all 4 steps complete, no compensations run
2. Failure at step 1: no compensations needed (nothing was reserved)
3. Failure at step 2 (flight): hotel compensation runs; payment does NOT run
4. Failure at step 3 (car): hotel + flight compensations run in REVERSE order (car first, then flight, then hotel)
5. Failure at step 4 (payment): all 3 previous compensations run in reverse
6. Idempotent compensations: calling compensation twice must not create two refund records
7. Final state: after any failure + compensation, the `BookingState` shows `failed=True` and all compensation records are present

## Setup

```bash
bash courses/course-39-distributed-systems/challenges/07-saga-choreography/setup.sh
cd ~/.kube-dojo-work/course-39/07-saga-choreography
python3 -m venv .venv && . .venv/bin/activate && pip install pytest
.venv/bin/pytest tests/ -v
```

## The API

```python
state = BookingState()
orchestrator = SagaOrchestrator(hotel_svc, flight_svc, car_svc, payment_svc)
result = orchestrator.book(state, booking_request)

# result.success: True if all steps completed
# result.failed_step: which step failed (1-4), or None
# state.compensations: list of compensation records in order run
```

## Key Design Principles

**Compensations must be idempotent**: the orchestrator may retry a compensation on timeout. The hotel service's `cancel_reservation(reservation_id)` must be safe to call twice — the second call should return "already cancelled" not create a second cancellation record.

**Compensation order is reverse execution order**: if steps 1, 2, 3 succeeded and step 4 fails, compensate in order: 3 (car cancel), 2 (flight cancel), 1 (hotel cancel). This matches the natural "unwind" of a stack.

**Step 4 (payment) has no compensation**: a charged card can only be refunded, not "un-charged". The payment service's `refund()` is the compensation for `charge()`. Make sure your implementation calls the correct compensation method for each step.
