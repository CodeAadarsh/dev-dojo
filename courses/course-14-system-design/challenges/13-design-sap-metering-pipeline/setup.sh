#!/usr/bin/env bash
# Plants the "Design a Usage Metering and Billing Pipeline" starter into the work directory.
# Idempotent — re-running does not overwrite an existing design.md.
set -euo pipefail

WORK="$HOME/.kube-dojo-work/13-design-sap-metering-pipeline"
mkdir -p "$WORK"

if [ ! -f "$WORK/design.md" ]; then
cat > "$WORK/design.md" << 'MDEOF'
# Usage Metering and Billing Pipeline Design

<!--
  verify.sh checks:
    1. All five ## headings are present
    2. ## Late Events mentions: watermark
    3. ## Billing Correctness OR ## Aggregation mentions: idempotent (or idempotency)
    4. ## Ingest Path mentions: kafka OR queue OR stream
  A strong answer explains why metering is harder than analytics and proves
  billing correctness under retries, crashes, and late-arriving events.
-->

## Requirements

<!-- Functional:
     - Event ingestion: services emit usage events (GPU-hours, API calls, storage GB-hours, network egress).
     - Event validation: verify tenant_id, event_type, quantity > 0, timestamp is plausible.
     - Idempotent aggregation: aggregate into hourly buckets per tenant per resource type.
     - Late event handling: accept events up to 24h late; include in correct hourly bucket.
     - Invoice generation: at billing cutoff, freeze monthly aggregate and hand to billing service.
     - Reconciliation: daily audit comparing raw event log total to aggregate table total.
     - Dashboard: near-real-time (< 5 min lag) usage dashboard for tenants.
     Non-functional: 50 000 events/sec, exactly-once semantics, invoice error < 0.001%.
     Capacity: derive Kafka partition count, aggregate table rows/day, storage. -->

## Ingest Path

<!-- Describe the path from service SDK to durable storage.
     Include: how events are validated (what fields? what rejects?),
     the idempotency key scheme (what prevents double-counting on retry?),
     the queue/stream technology, partitioning strategy (by tenant_id?).
     Key question: how do you prevent a service outage from causing metering data loss?
     Key question: what happens if the ingest API crashes after writing to Kafka but
     before acknowledging the SDK? Does the SDK retry? Is that safe? -->

## Aggregation

<!-- Streaming aggregation: tumbling windows, hourly buckets, state store.
     What technology? (Flink, Spark Streaming, Kafka Streams)
     Exactly-once semantics: how does the engine guarantee no double-counting across restarts?
     What is a checkpoint? What does the engine replay when it restarts from a checkpoint?
     How is the aggregate written to the DB atomically with the checkpoint? -->

## Late Events

<!-- What is a watermark and how does it work?
     Explain the late event problem: event_time vs processing-time windows.
     Show why a processing-time window mis-assigns events that arrive after midnight.
     Show how an event-time window + watermark handles the same event correctly.
     What is the formula W(t) = max(event_time) - allowed_lateness?
     What happens to events that arrive after the watermark has passed the window?
     What is the trade-off between larger allowed_lateness and invoicing delay? -->

## Billing Correctness

<!-- Idempotent aggregation mechanism: how does the aggregate table handle duplicate writes?
     (e.g., UPSERT, INSERT ... ON CONFLICT DO UPDATE with event_id dedup set, or Flink exactly-once)
     Billing cutoff freeze: how do you snapshot the aggregate and hand it to billing without
     a race between the last-minute aggregation job and the invoice generator?
     Reconciliation: how do you compare the raw event log total to the aggregate table total?
     What discrepancy threshold triggers an alert? What is the runbook? -->
MDEOF
fi

echo
echo "Work directory : $WORK"
echo
echo "Task           : fill every section of design.md so verify.sh passes."
echo
echo "  Required sections (level-2 headings):"
echo "    ## Requirements"
echo "    ## Ingest Path       (must mention: kafka, queue, or stream)"
echo "    ## Aggregation       (must mention: idempotent or idempotency)"
echo "    ## Late Events       (must mention: watermark)"
echo "    ## Billing Correctness"
echo
echo "Verify + flag  : bash courses/course-14-system-design/challenges/13-design-sap-metering-pipeline/verify.sh"
