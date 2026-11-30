# Solution — Design a Usage Metering and Billing Pipeline

The flag is `KUBE{exactly_once_aggregation_bills_right}`.

---

## Capacity (derived)

```
Events/sec                  = 50 000
Event size                  = 256 bytes
Ingest throughput           = 50 000 × 256 = 12.5 MB/sec

Events/day                  = 50 000 × 86 400 = 4 320 000 000
Raw storage/day             = 4 320 000 000 × 256 = ~1 108 GB/day uncompressed
Compressed (10:1 ratio)     = ~111 GB/day

Kafka retention (7 days)    = 111 × 7 = 777 GB

Kafka partitions:
  Kafka partition throughput ≈ 100 MB/sec write (conservative, commodity disk)
  Required: 12.5 MB/sec write → 1 partition is sufficient
  BUT: for consumer parallelism and tenant ordering, partition by tenant_id
  10 000 tenants / expected consumer parallelism of 50 → 50 partitions minimum
  Pick 100 partitions for headroom.

Aggregate table rows/day:
  Tenants × hours × event_types = 10 000 × 24 × 4 = 960 000 rows/day
  Monthly aggregate: 960 000 × 30 = 28 800 000 rows/billing period
  Row size ≈ 150 bytes → 28.8M × 150 = 4.3 GB aggregate table per month
  Very manageable; fits in a single PostgreSQL instance with index on (tenant_id, bucket_hour).

Flink state store:
  Open windows at any time ≈ 24h of hourly windows × 10 000 tenants × 4 event types
  = 24 × 10 000 × 4 = 960 000 open window states
  Each window state: tenant_id (16B) + bucket_hour (8B) + running_sum (8B) = ~200 bytes
  Total in-memory state: 960 000 × 200 = ~192 MB — fits comfortably in Flink task manager heap.
```

---

## Architecture

```
  Microservice (GPU job completion / API call)
       |
       | POST /v1/usage
       |   { event_id: uuid,  tenant_id: uuid,  event_type: "gpu_hours",
       |     quantity: float64,  event_time: RFC3339,  service_id: string }
       v
  ┌──────────────────────────────────┐
  │  Usage Ingest API (stateless)    │  validates; deduplicates by event_id via
  │  - validates schema              │  Redis SET NX (TTL=48h); writes to Kafka
  │  - rejects quantity ≤ 0         │
  │  - rejects event_time > now+5m   │  (future events = clock skew)
  │  - rejects event_time < now-25h  │  (beyond late tolerance)
  └──────────────┬───────────────────┘
                 |
                 v  Kafka (100 partitions, keyed by tenant_id)
  ┌──────────────────────────────────────────────────────┐
  │  Flink Streaming Aggregation Job                     │
  │  - event-time windowing: 1h tumbling windows         │
  │  - watermark: W(t) = max(event_time) - 24h           │
  │  - state: TumblingEventTimeWindow → SUM(quantity)    │
  │  - exactly-once: Flink checkpoints every 10s         │
  │  - 2PC JDBC sink → aggregate_table                   │
  └──────────┬───────────────────────────────────────────┘
             |
     ┌───────┴──────────────┐
     v                      v
  ┌──────────────────┐   ┌────────────────────────────────┐
  │  aggregate_table  │   │  Raw Event Archive (S3/GCS)   │
  │  (tenant, hour,   │   │  Parquet, partitioned by date  │
  │   event_type,     │   │  Retained 90 days              │
  │   quantity_sum)   │   │  Used for reconciliation       │
  └──────────────────┘   └────────────────────────────────┘
             |
     ┌───────┴──────────────┐
     v                      v
  Billing Service        Dashboard Service
  (reads on cutoff)      (reads with 5-min lag)
```

---

## Ingest Path

### Event schema

```json
{
  "event_id":   "550e8400-e29b-41d4-a716-446655440000",
  "tenant_id":  "acme-corp",
  "event_type": "gpu_hours",
  "quantity":   2.5,
  "event_time": "2024-01-31T23:55:00Z",
  "service_id": "inference-cluster-eu-1"
}
```

Validation rules at the ingest API:
- `event_id`: required, UUID format, used as the idempotency key
- `tenant_id`: required, must exist in the tenant registry
- `event_type`: must be one of `{gpu_hours, api_calls, storage_gb_hours, network_egress_gb}`
- `quantity`: must be > 0 (reject zero or negative usage events)
- `event_time`: must be within (now - 25h, now + 5m) — the +5m tolerance allows for small clock skew on the emitting service; events older than 25h are beyond the 24h late-event window and are rejected

### Idempotency at the ingest layer

Each event carries a UUID `event_id` chosen by the emitting service. The ingest API does:

```
1. SETNX metering:dedup:{event_id} "1" EX 172800   (Redis; TTL = 48h)
2. If SETNX returned 0: event already seen → return HTTP 200 (idempotent replay)
3. If SETNX returned 1: new event → write to Kafka and return HTTP 201
```

The 48h TTL covers the 24h late-event window plus a safety margin. Events older than 24h are already rejected at validation, so the dedup key will never be queried after expiry.

### Kafka partitioning

Partition key = `tenant_id`. This guarantees ordering within a tenant (useful for sequence-based billing) and distributes load across partitions proportional to tenant activity.

```
100 partitions
Replication factor: 3
Retention: 7 days (covers pipeline restarts and reprocessing)
Compression: lz4 (fast, good ratio for JSON)
```

### SDK retry safety

The emitting service SDK retries on network errors (HTTP 5xx, timeouts) with exponential backoff. Because the ingest API is idempotent on `event_id`, retries are safe. The SDK must set the same `event_id` on all retries for the same logical event.

---

## Aggregation

### Technology choice: Apache Flink

Flink is selected over Spark Streaming and Kafka Streams for three reasons:
1. **True event-time windowing with watermarks** — built-in, production-proven
2. **Exactly-once end-to-end** — Chandy-Lamport distributed snapshots + 2PC sinks
3. **Low-latency** — sub-second checkpoint intervals; < 1s end-to-end latency for dashboard

### Window definition

```
TumblingEventTimeWindow(1 hour)
  key: (tenant_id, event_type)
  aggregate: SUM(quantity)
  allowed lateness: 24h
  late data side output: forward to reconciliation queue
```

### Exactly-once: Flink checkpoints

Every 10 seconds, Flink:
1. Injects a checkpoint barrier into every Kafka partition
2. Each task manager snapshots its in-memory state (window partial sums) to S3 when it receives barriers from ALL upstream tasks
3. The checkpoint record includes: Kafka consumer offsets + window state

On restart from a failure:
1. Flink reloads the last successful checkpoint from S3
2. Re-reads Kafka from the saved consumer offset (re-processes events since checkpoint)
3. Because window state was snapshotted, re-processed events update the same partial sum (addition is idempotent for accumulation from a fresh state at the checkpoint)

### JDBC sink — 2-phase commit

The aggregate_table write uses Flink's `TwoPhaseCommitSinkFunction`:
1. **Pre-commit**: write aggregate rows to a staging area in the DB
2. **Commit**: when Flink checkpoints, also commits the DB transaction
3. **If the job crashes after pre-commit but before checkpoint**: the staging transaction is rolled back on restart

This ensures: the aggregate_table is never updated with partial window results.

### Aggregate table schema

```sql
CREATE TABLE usage_aggregates (
    tenant_id    TEXT        NOT NULL,
    bucket_hour  TIMESTAMPTZ NOT NULL,
    event_type   TEXT        NOT NULL,
    quantity_sum NUMERIC(20,6) NOT NULL DEFAULT 0,
    updated_at   TIMESTAMPTZ NOT NULL DEFAULT now(),
    PRIMARY KEY (tenant_id, bucket_hour, event_type)
);
-- For billing queries: range scan per tenant per period
CREATE INDEX ON usage_aggregates (tenant_id, bucket_hour);
```

The `PRIMARY KEY` constraint (tenant_id, bucket_hour, event_type) ensures `INSERT ... ON CONFLICT DO UPDATE SET quantity_sum = quantity_sum + EXCLUDED.quantity_sum` is an idempotent upsert — the Flink sink can safely retry the write.

---

## Late Events

### The billing gap problem

```
Timeline:
  23:55  Tenant X starts a GPU job (100 GPU-hours queued)
  00:00  Billing period midnight cutoff
  00:07  GPU job completes; usage event emitted with event_time=23:55

The event has event_time in December but arrives at 00:07 in January.

Naive pipeline (processing-time windows):
  Window [00:00, 01:00): includes only events RECEIVED in this window
  → event received at 00:07 → assigned to January's window
  → December is underbilled by 100 GPU-hours → $12 000 discrepancy

Correct pipeline (event-time windows with watermarks):
  Window [23:00, 00:00): covers event_time in this range
  → event has event_time=23:55 → belongs to December's [23:00, 00:00) window
  → watermark says "we're still accepting late events for this window"
  → December is correctly billed 100 GPU-hours
```

### Watermark algorithm

A **watermark** W(t) is the streaming engine's promise: "I will not receive any more events with event_time < W(t)." Once W(t) passes the end of a window, the window is closed and its final aggregate is emitted.

```
Watermark formula:
  W(t) = max(event_time seen across all partitions) - allowed_lateness
       = max_seen_event_time - 24h

Window [23:00, 00:00) is closed when:
  W(t) > 00:00:00
  i.e., max(event_time seen) > 00:00:00 + 24h = 2024-01-02T00:00:00Z

At that point (the next day's midnight), Flink emits the final aggregate for
the December [23:00, 00:00) window.
```

### Trade-off table

| allowed_lateness | Late events accepted | Window emit delay | Invoicing delay |
|------------------|---------------------|-------------------|-----------------|
| 0                | None — real-time only | Immediate         | Instant         |
| 1 hour           | Arrive up to 1h late  | +1h after window end | +1h          |
| 24 hours         | Arrive up to 24h late | +24h after window end | +24h        |
| 7 days           | Arrive up to 7d late  | +7d after window end  | +7d         |

We choose 24h: matches the SLA ("accept up to 24h late"), delays invoice generation by one day (acceptable — invoices are monthly).

### After the window closes: side output

Events that arrive after the watermark has passed the window (i.e., `event_time < W(t) - allowed_lateness`) are emitted to a side output stream. These "dropped late events" are:
1. Written to the reconciliation queue for manual review
2. Alerting triggered if the count exceeds 0.001% of daily volume (billing threshold)
3. Never silently discarded — finance must sign off on any dropped late event

---

## Billing Correctness

### Idempotent aggregation

The aggregate_table uses an `INSERT ... ON CONFLICT DO UPDATE` pattern:

```sql
INSERT INTO usage_aggregates (tenant_id, bucket_hour, event_type, quantity_sum)
VALUES ($1, $2, $3, $4)
ON CONFLICT (tenant_id, bucket_hour, event_type)
DO UPDATE SET
    quantity_sum = usage_aggregates.quantity_sum + EXCLUDED.quantity_sum,
    updated_at   = now();
```

This write is idempotent **only if** the same event is not counted twice in the streaming layer. Flink's exactly-once checkpointing guarantees that: each Kafka offset is consumed exactly once per checkpoint recovery.

### Billing cutoff freeze

```
1. T=00:00:00 (billing period end)
   Flink continues running — it must collect late events for 24h more.
   Billing service cannot read aggregate_table yet (still being updated).

2. T=24:00:00 (allowed_lateness expires for the last window)
   Flink emits final aggregates for all December windows.
   Billing service waits for a "December-closed" event from Flink (a Kafka
   message on a control topic).

3. T=24:00:00 + pipeline delay (minutes)
   Billing service reads a snapshot:
     CREATE TABLE billing_snapshot_december AS
     SELECT * FROM usage_aggregates
     WHERE bucket_hour >= '2024-12-01' AND bucket_hour < '2025-01-01';
   This snapshot is immutable. Invoice generation reads from the snapshot.

4. T+minutes: invoices generated from billing_snapshot_december.
   The snapshot can be re-read any number of times; re-running the invoice
   job produces the same output (idempotent invoice generation).
```

### Daily reconciliation

```sql
-- Reconciliation: compare raw event archive to aggregate table
-- Step 1: sum raw events from S3 (using an external query engine like Athena)
SELECT
    tenant_id,
    DATE_TRUNC('month', event_time) AS billing_month,
    event_type,
    SUM(quantity)                   AS raw_total
FROM raw_events_archive
WHERE event_time >= '2024-12-01' AND event_time < '2025-01-01'
GROUP BY 1, 2, 3;

-- Step 2: sum aggregate table
SELECT
    tenant_id,
    DATE_TRUNC('month', bucket_hour) AS billing_month,
    event_type,
    SUM(quantity_sum)                AS agg_total
FROM usage_aggregates
WHERE bucket_hour >= '2024-12-01' AND bucket_hour < '2025-01-01'
GROUP BY 1, 2, 3;

-- Step 3: join and find discrepancies
-- A discrepancy > 0.001% of raw_total triggers a P2 alert.
```

**Alert threshold:** `abs(raw_total - agg_total) / raw_total > 0.00001` (0.001%).

**Runbook for discrepancy:**
1. Check Flink job logs around the discrepancy timestamp for checkpoint failures
2. Query the dropped-late-events side output queue — are there events beyond the 24h window?
3. Check the ingest API dedup Redis for any `event_id` that appears in the raw archive but not in Kafka consumer-group committed offsets
4. If discrepancy is from dropped late events: apply a corrective aggregate with finance sign-off
5. If discrepancy is from a Flink checkpoint bug: re-run Flink from the checkpoint preceding the billing period with savepoint-based replay

---

## Failure modes

| Scenario | Effect | Protection |
|----------|--------|------------|
| Ingest API pod crashes mid-write | SDK retries with same event_id; dedup layer rejects duplicate | Redis SETNX idempotency; Kafka at-least-once + Flink dedup |
| Flink task manager crashes | In-memory window state lost | Checkpoint replay; re-reads from last Kafka offset in checkpoint |
| Kafka partition leader failover | Flink consumer pauses briefly | ISR replication (factor 3); consumer resumes from committed offset |
| Late event exceeds 24h window | Event dropped to side output | Alert + manual reconciliation queue |
| Billing DB primary fails during cutoff | In-flight aggregate writes lost | ACID + WAL; standby promotion < 30s; Flink retries 2PC from checkpoint |
| Duplicate event_id from misconfigured service | Dedup key in Redis blocks second write | SETNX returns 0; SDK receives 200 (idempotent) |

---

## What a staff engineer pushes back on

1. **"Can we just use a Kafka consumer that increments a Redis counter per tenant per hour?"** — Redis counters have no transactional boundary with Kafka offsets. If the consumer crashes after incrementing Redis but before committing the Kafka offset, the event is re-processed and the counter is incremented twice. You'd need to solve the same exactly-once problem you're trying to avoid — Flink's checkpoint + 2PC is the right solution.

2. **"Why not process-time windows? They're simpler."** — Process-time windows assign events to the window in which they *arrive*, not in which they *occurred*. For billing, the customer is charged for when their workload ran, not when our pipeline happened to receive the event. A delayed event from December must be billed to December. The complexity of watermarks is the correctness cost of financial-grade billing.

3. **"24 hours of allowed_lateness means we can't generate invoices until 48h after period end."** — Correct. For monthly invoices (generated on the 1st of each month), a 48h delay means invoices go out on the 3rd. This is commercially acceptable for cloud billing (AWS, GCP, Azure all have similar invoice generation delays). If needed, generate a preliminary invoice on the 1st and a final invoice on the 3rd — flag any delta for customer notification.

4. **"The dedup Redis is a single point of failure — what if it goes down?"** — Use Redis Cluster with 3 primary shards × replication factor 2. Even with one shard down, the ingest API can proceed with degraded dedup coverage (some events may pass dedup). The streaming layer's exactly-once checkpoint provides a second safety net: even if two identical events enter Kafka, Flink's windowed aggregation with idempotent upserts to the aggregate table handles them correctly as long as the UPSERT is a delta-add (not a set). Our schema uses `quantity_sum + EXCLUDED.quantity_sum` which would double-count — so a Redis outage must trigger an ingest API circuit-breaker that rejects new events until Redis is restored, or switches to a local in-memory dedup set (acceptable for short outages < 10 min).
