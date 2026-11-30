#!/usr/bin/env bash
# Plants the "Design a Payment Ledger" starter into the work directory.
# Idempotent — re-running does not overwrite an existing design.md.
set -euo pipefail

WORK="$HOME/.kube-dojo-work/07-design-a-payment-ledger"
mkdir -p "$WORK"

if [ ! -f "$WORK/design.md" ]; then
cat > "$WORK/design.md" << 'MDEOF'
# Payment Ledger Design

<!--
  Fill in every section. verify.sh checks:
    1. All six ## headings are present
    2. ## Idempotency mentions: outbox, unique_constraint, or optimistic_lock
    3. ## Data Model mentions: double_entry (or "double entry") AND paise
  A strong answer explains the dual-write problem and proves exactly-once capture.
-->

## Requirements

<!-- Functional: payment intent, capture, refund, settlement, balance query, reconciliation.
     Non-functional: latency SLA, availability, consistency model (strong/eventual), durability.
     State why strong consistency is required here and not for social feed likes. -->

## Capacity

<!-- Derive from the spec:
     - 15M transactions/day → transactions/sec (average and 3× peak)
     - Ledger writes/sec (2 entries per transaction + retries)
     - Webhook throughput (up to 3 retries per transaction)
     - Storage/year for ledger_entries table
     Show arithmetic. Units matter. -->

## API

<!-- Payment intent: POST /v1/payments → returns payment_id, status=PENDING
     Capture: POST /v1/payments/{payment_id}/capture
     Refund: POST /v1/payments/{payment_id}/refund
     Balance: GET /v1/accounts/{account_id}/balance
     Idempotency key: where does it live? (header? request body? unique constraint?) -->

## Data Model

<!-- Schema for: payments, ledger_entries, idempotency_keys, outbox_events.
     Amounts: int64 paise only — never float.
     Double entry: every debit has a matching credit; sum must equal zero.
     Explain what a double_entry ledger row looks like (entry_type, amount_paise, account_id). -->

## Idempotency

<!-- Name and explain one mechanism:
     - outbox: same ACID tx as ledger write; relay publishes to Kafka; consumers idempotent
     - unique_constraint: idempotency_key column with UNIQUE constraint; duplicate INSERT → conflict
     - optimistic_lock: version column; second writer sees stale version and aborts
     Explain WHY header-only idempotency keys are insufficient (the dual-write problem). -->

## Reconciliation

<!-- Daily/hourly audit:
     SELECT SUM(amount_paise) FROM ledger_entries WHERE entry_type='DEBIT' should equal
     SELECT SUM(amount_paise) FROM ledger_entries WHERE entry_type='CREDIT'.
     What discrepancy threshold triggers an alert?
     What does the runbook say when reconciliation fails?
     How do you trace a discrepancy to a specific transaction? -->
MDEOF
fi

echo
echo "Work directory : $WORK"
echo
echo "Task           : fill every section of design.md so verify.sh passes."
echo
echo "  Required sections (level-2 headings):"
echo "    ## Requirements"
echo "    ## Capacity"
echo "    ## API"
echo "    ## Data Model   (must mention: double_entry, paise)"
echo "    ## Idempotency  (must mention one of: outbox, unique_constraint, optimistic_lock)"
echo "    ## Reconciliation"
echo
echo "Verify + flag  : bash courses/course-14-system-design/challenges/07-design-a-payment-ledger/verify.sh"
