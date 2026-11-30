# Solution: Saga Orchestrator

## Complete Implementation

```python
def book(self, state: BookingState, req: BookingRequest) -> SagaResult:
    completed_steps = []

    def compensate(failed_step: int):
        # Run compensations in reverse order for completed steps
        comp_map = {
            1: ("cancel_hotel",   lambda: self.hotel.cancel(state.hotel_reservation_id)),
            2: ("cancel_flight",  lambda: self.flight.cancel(state.flight_ticket_id)),
            3: ("cancel_car",     lambda: self.car.release(state.car_hold_id)),
            4: ("refund_payment", lambda: self.payment.refund(state.payment_charge_id)),
        }
        for step in reversed(completed_steps):
            action, fn = comp_map[step]
            try:
                fn()
                state.compensations.append(
                    CompensationRecord(step=step, action=action, success=True))
            except Exception:
                state.compensations.append(
                    CompensationRecord(step=step, action=action, success=False))
        state.failed = True
        state.failed_step = failed_step

    try:
        state.hotel_reservation_id = self.hotel.reserve(req.hotel_room, req.booking_id)
        completed_steps.append(1)

        state.flight_ticket_id = self.flight.book(req.flight_num, req.booking_id)
        completed_steps.append(2)

        state.car_hold_id = self.car.hold(req.car_type, req.booking_id)
        completed_steps.append(3)

        state.payment_charge_id = self.payment.charge(
            req.card_token, req.amount_cents, req.booking_id)
        completed_steps.append(4)

        state.success = True
        return SagaResult(success=True, failed_step=None, state=state)

    except StepFailed as e:
        compensate(e.step)
        return SagaResult(success=False, failed_step=e.step, state=state)
```

## Decision Walkthrough

### Why `completed_steps` tracks what succeeded

We only compensate steps that completed successfully. If step 2 failed, step 2's service call didn't go through — there's nothing to compensate for step 2. We only compensate steps 1 through (failed_step - 1). Using a `completed_steps` list tracks this naturally: we append to the list only after a step succeeds.

### Why reverse order matters

Compensations must undo in reverse execution order because later steps may depend on earlier steps' state. Example: cancelling the hotel before the flight is wrong if the hotel cancellation sends a notification that includes flight details. More generally: operations should be undone in LIFO order (like a call stack).

### Production enhancements

In production, the orchestrator itself must be durable:
1. Store saga state to a database before each step
2. On crash/restart, resume from the last known state (idempotent step calls via `booking_id`)
3. Compensations are retried with exponential backoff on transient failures (network timeouts ≠ permanent failures)

## Production Pitfalls

1. **Compensation failures**: what if the compensation itself fails? The orchestrator must retry with backoff. Ultimately, if compensation cannot complete, an operator must intervene. Store compensation state durably and alert on stuck compensations.

2. **Pivot transaction**: the payment step (step 4) is the "pivot" — once it succeeds, the saga is committed in the business sense. If the saga orchestrator crashes after charging the card but before recording the charge ID, the customer was charged but the system thinks the saga failed. Handle this by writing the charge ID to durable storage before returning success from the payment step.

3. **Semantic correctness of compensations**: "cancel hotel" may send an email to the hotel. Running it twice sends two emails. Even if the hotel's internal DB is idempotent, the side effects (emails, notifications) may not be. Compensations must track their own execution state, not just the resource state.
