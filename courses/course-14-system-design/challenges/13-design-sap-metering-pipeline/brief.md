# Design a Usage Metering and Billing Pipeline

Your team owns the metering infrastructure for a cloud platform (SAP AI Core-style). Every API call, every token consumed by an LLM inference, every GB-hour of compute — all of it generates a **usage event** that must be aggregated, stored, and fed into the billing system at the end of the billing period. A finance team audit flag: *"Customer X's invoice for October shows 12 400 GPU-hours. Our internal metering system recorded 12 395. The 5-hour discrepancy is worth $12 000. Where did those events go?"*

You are the engineer who has to answer that question — and redesign the pipeline so it never happens again.

## Context

`setup.sh` creates a work directory:

```
~/.kube-dojo-work/13-design-sap-metering-pipeline/
└── design.md    # fill every required section
```

## Why metering is harder than analytics

A logging or analytics pipeline can tolerate occasional data loss — a 0.01% drop rate in page views is acceptable. A **billing pipeline cannot**. The requirements are:

1. **No event must be lost** — a dropped usage event means under-billing the customer (revenue loss) or under-recording their usage (audit failure).
2. **No event must be counted twice** — an at-least-once delivery pipeline that retries on failure can double-count, over-billing customers. This causes customer support escalations and regulatory exposure.
3. **Late events must be handled** — a compute job runs from 23:55 to 00:05. Its completion event arrives at 00:07. The billing period closed at 00:00. This event is "late" — it belongs in December but arrived in January's pipeline. The system must handle late events correctly.

## Scale targets

Design for a mid-tier cloud platform:

| Metric | Value |
|--------|-------|
| Tenants | 10 000 |
| Usage events/sec | 50 000 |
| Event types | GPU-hours, API calls, storage GB-hours, network egress GB |
| Event size | 256 bytes |
| Billing period | Monthly; hourly roll-up for real-time dashboards |
| Late event tolerance | Accept up to 24h late |
| Invoice generation | 1st of each month, 09:00 IST |

## Functional Requirements

1. **Event ingestion** — services emit usage events to the pipeline (push model via SDK/agent).
2. **Event validation** — verify tenant_id, event_type, quantity > 0, timestamp is plausible.
3. **Idempotent aggregation** — aggregate events into hourly buckets per tenant per resource type. Reprocessing the same events must not change the aggregate.
4. **Late event handling** — events arriving up to 24h after their event_time are included in the correct hourly bucket.
5. **Invoice generation** — at billing cutoff, freeze the monthly aggregate and hand it to the billing service.
6. **Reconciliation** — daily audit comparing the event log total to the aggregate table total.
7. **Dashboard** — near-real-time (< 5 min lag) usage dashboard for tenants.

## Non-Functional Requirements

| Property | Target |
|----------|--------|
| Exactly-once aggregation | No event counted twice, no event dropped |
| Throughput | 50 000 events/sec |
| Late event tolerance | Accept up to 24h late; reject after 24h |
| Billing correctness | Invoice error < 0.001% of total (financial-grade) |
| Availability | 99.9% (metering; billing cutoff has tighter SLA: 99.99% for the final hour) |

## Capacity Estimation

Starting numbers:

| Parameter | Value |
|-----------|-------|
| Events/sec | 50 000 |
| Event size | 256 bytes |
| Events/day | 50 000 × 86 400 = 4 320 000 000 |
| Raw storage/day | 4 320 000 000 × 256 bytes = 1 108 GB/day |
| Compressed (10:1) | 110 GB/day |
| Kafka retention (7 days) | 110 × 7 = 770 GB |

Derive: Kafka partitions needed (at 100 MB/s per partition), aggregate table rows/day (10 000 tenants × 24 hours × event_types), storage for aggregate table, throughput of the streaming aggregation layer.

## Mission

Write `design.md` with all five required sections.

### Required sections

| Section heading | What a strong answer covers |
|-----------------|-----------------------------|
| `## Requirements` | Functional + non-functional + capacity derived |
| `## Ingest Path` | SDK/agent → Kafka; validation; idempotency key on events; Kafka partitioning strategy |
| `## Aggregation` | Streaming aggregation (Flink/Spark Streaming/Kafka Streams); exactly-once semantics; hourly tumbling windows; state store |
| `## Late Events` | What is a watermark; how the streaming engine handles late events; the late event tolerance window; what happens after the window closes |
| `## Billing Correctness` | Idempotent aggregation mechanism; reconciliation between raw event log and aggregate table; the billing cutoff freeze process |

### Key design decisions the verifier checks

Your `## Late Events` section must mention **watermark**.

Your `## Billing Correctness` OR `## Aggregation` section must mention **idempotent** (or idempotency).

Your `## Ingest Path` must mention **kafka** or **queue** or **stream**.

## The late event problem — the billing gap

```
Timeline:
  23:55  Tenant X starts a GPU job (100 GPU-hours)
  00:00  Billing period midnight cutoff
  00:07  GPU job completes; usage event emitted with event_time=23:55

The event has event_time in December but arrives in January.

Naive pipeline (processing-time windows):
  Window [00:00, 01:00): includes only events RECEIVED in this window
  → event received at 00:07 → assigned to January's window
  → December is underbilled by 100 GPU-hours

Correct pipeline (event-time windows with watermarks):
  Window [23:00, 00:00): includes events with event_time in this range
  → event has event_time=23:55 → belongs to December's [23:00, 00:00) window
  → watermark says "we've seen events up to 00:05; we're confident the
     [23:00,00:00) window is complete enough to close after a 24h grace period"
```

## Watermarks explained

A **watermark** is the streaming engine's estimate of "how far behind real time is the latest event we've fully processed." It answers the question: *"Are we still expecting late events for window W?"*

```
Watermark algorithm:
  W(t) = max(event_time seen so far) - allowed_lateness
       = 00:05:00 - 24 hours
       = yesterday 00:05:00

Window [23:00, 00:00) is considered "closed" when W(t) > 00:00:00
  i.e., when we've processed events up to 24:00:00 + 24h = tomorrow 00:00:00
  At that point, we emit the final aggregate for window [23:00, 00:00).
```

For billing, the trade-off is: larger `allowed_lateness` → more accurate billing (fewer dropped late events) → more state to hold in memory and more delay before invoicing.

## Architecture sketch

```
  Microservice (GPU job completion)
       |
       | POST /v1/usage  { event_id, tenant_id, event_type, quantity, event_time }
       v
  ┌──────────────────────┐
  │  Usage Ingest API     │  validates; deduplicates by event_id; writes to Kafka
  └──────────┬───────────┘
             |
             v  Kafka (partitioned by tenant_id for ordering within tenant)
  ┌──────────────────────────────────────────┐
  │  Flink Streaming Aggregation Job         │
  │  - event-time windowing (1h tumbling)    │
  │  - watermark: allowed_lateness=24h       │
  │  - state: TumblingWindow → SUM(quantity) │
  │  - exactly-once: Flink checkpoints       │
  └──────────────────────────────────────────┘
             |
     ┌───────┴──────────┐
     v                  v
  ┌──────────────┐   ┌──────────────────────────┐
  │  Aggregate   │   │  Raw Event Archive (S3)  │
  │  Table (DB)  │   │  (for reconciliation)    │
  └──────────────┘   └──────────────────────────┘
             |
     ┌───────┘
     v
  Billing Service (reads aggregate table on cutoff)
  Dashboard Service (reads aggregate table with 5-min lag)
```

## Exactly-once semantics in streaming

Flink achieves exactly-once using distributed snapshots (Chandy-Lamport algorithm):

1. Every 10 seconds, Flink injects a "barrier" message into every Kafka partition.
2. Each operator flushes its state to a checkpoint store (S3 or HDFS) when it receives barriers from all upstream operators.
3. The checkpoint includes: Kafka consumer offsets + window state (partial sums).
4. If the job crashes and restarts, it reloads from the last checkpoint and re-reads from the saved Kafka offsets — no duplicate processing.

The DB write is included in the checkpoint transaction (using the Flink JDBC sink with exactly-once mode), ensuring the aggregate table never sees partial window results.

## Verify

```bash
bash courses/course-14-system-design/challenges/13-design-sap-metering-pipeline/verify.sh
```

All five sections + watermark + idempotent + kafka/queue/stream → flag printed.
