#!/usr/bin/env bash
# setup.sh — plants the production post-mortem discovery challenge
set -euo pipefail

WORK="$HOME/.kube-dojo-work/course-39/12-production-postmortem"
mkdir -p "$WORK"

cat > "$WORK/postmortem.md" << 'MDEOF'
# Merkato Post-Mortem: Payment Cascade — 2024-09-14

**Severity**: SEV-1
**Duration**: 14:23 – 18:41 UTC (4h 18m)
**Services affected**: Payments, Orders, Inventory, Notification
**Customer impact**: 100% of checkout flow unavailable; ~$2.1M in lost GMV

---

## Summary

A routine deployment of the Inventory service at 14:17 UTC triggered a cascading
failure that rendered the entire checkout flow unavailable for 4 hours and 18 minutes.
The outage was resolved by rolling back the Inventory deployment and manually restarting
the Orders and Payments services.

---

## Architecture Context

Merkato's checkout flow at the time of the incident:

```
Customer → [API Gateway]
                │
                ▼
         [Orders Service]  ← HTTP sync call →  [Inventory Service]
                │                                      │
                │ HTTP sync call                       │ gRPC sync call
                ▼                                      ▼
        [Payments Service]                    [Postgres DB (inventory)]
                │
                │ async (Kafka)
                ▼
       [Notification Service]
```

**Key configuration facts at time of incident:**

| Service      | Instances | Timeout  | Retries | Circuit Breaker | Connection Pool |
|--------------|-----------|----------|---------|-----------------|-----------------|
| Orders       | 8         | 30s      | 3       | None            | 100 connections |
| Inventory    | 4         | 10s      | 2       | None            | 20 connections  |
| Payments     | 6         | 20s      | 3       | None            | 50 connections  |
| Notification | 3         | 5s       | 1       | None            | N/A (Kafka)     |

Orders calls Inventory synchronously on every checkout request.
Orders calls Payments synchronously after Inventory confirms stock.
Payments writes to its own Postgres database; this was not degraded during the incident.

---

## Timeline

**14:17:03** — Inventory v2.4.1 deployed to production (4 pods rolling update).
              Change: added a new `/v2/batch-reserve` endpoint (no changes to existing routes).
              The deploy itself completed successfully in 90 seconds.

**14:17:45** — Inventory v2.4.1 fully live. All health checks green.

**14:19:00** — Inventory Postgres slow query alert fires (P95 query time: 180ms, threshold: 150ms).
              On-call engineer acknowledges, begins investigation. Query is a full table scan
              introduced by missing index on new batch_reservations table created by v2.4.1
              migration.

**14:21:10** — Inventory Postgres P95 climbs to 420ms. Some reserve requests begin timing out
              (Inventory's own 10s timeout to Postgres is not hit, but response latency to
              Orders is now 300–400ms per request instead of normal 8ms).

**14:23:00** — First Orders error rate alarm: 2.3% of checkout requests returning 503.
              Orders is receiving 503s back from Inventory on slow requests.

**14:23:40** — Orders error rate climbs to 18%. Orders is now retrying failed Inventory calls
              3 times with no backoff (retry-immediately). With 500 req/s arrival and
              30s timeout × 3 retries = 90s max wait per request, inflight connections
              to Inventory from Orders has grown from 400 to 3,200.

**14:24:15** — Inventory connection pool (20 connections max) exhausted. All new requests
              from Orders receive "connection refused" immediately. Inventory health checks
              still passing (health check endpoint does not use the connection pool).

**14:24:30** — Orders error rate: 94%. Orders pods are now holding ~3,200 goroutines
              blocked waiting on Inventory responses. Orders memory usage: 6.8GB (normal: 1.2GB).

**14:25:02** — First Orders pod OOMKilled (8GB limit). Kubernetes replaces it.
              New pod immediately receives traffic, immediately fills with blocked goroutines.

**14:25:30** — All 8 Orders pods cycling between OOMKill and restart every 45–90 seconds.
              Kubernetes restart loop begins.

**14:26:00** — API Gateway starts returning 502 for all checkout requests (Orders pods
              not healthy long enough to serve requests).

**14:26:10** — Payments service error rate alarm fires: 100% error rate.
              Payments is receiving zero requests (Orders is down) but its Kafka consumer
              is processing a backlog of notifications from before the outage. This alarm
              is a false positive caused by the alert query dividing successful_payments by
              total_requests_to_payments, which is now 0. Alert configuration bug.

**14:28:00** — On-call engineer pivots from Postgres slow query investigation to Orders OOMKill.
              Assumes Orders memory leak. Begins heap dump analysis.

**14:35:00** — Second on-call engineer joins. Correctly identifies goroutine leak from blocked
              Inventory HTTP calls by examining Orders goroutine dump.

**14:40:00** — Decision: add Inventory circuit breaker to Orders. Deployment begins.

**14:52:00** — Orders v3.1.1 deployed with circuit breaker (threshold: 50% error rate,
              window: 10s, recovery timeout: 30s). Orders pods stabilize.
              Error rate drops to 65% (circuit is half-open, probing).

**15:10:00** — Circuit breaker still tripping. Root cause (Inventory Postgres slow query)
              not yet fixed. Orders is functional but checkout still failing for Inventory
              calls.

**15:15:00** — DBA identifies missing index. Index creation begins on 180M-row table.
              Estimated completion: 2.5 hours (online index build, non-blocking).

**15:15:00 – 17:45:00** — Inventory Postgres index building. Checkout failure rate stabilizes
              at ~65% during this window (Inventory query latency still elevated).

**17:45:00** — Index build complete. Inventory Postgres P95 drops to 6ms.
              Orders circuit breaker transitions to CLOSED. Checkout error rate drops to 0.3%.

**18:00:00** — All services healthy. Checkout success rate back to 99.7%.

**18:41:00** — Post-incident review begins. SEV-1 officially closed.

---

## What Was Tried (and Failed)

1. **14:28 – 14:35**: Heap dump analysis of Orders. Wasted 7 minutes. The issue was goroutines,
   not heap allocations.

2. **14:52**: Deploying circuit breaker to Orders fixed the OOMKill loop but did NOT fix checkout.
   Customers still saw ~65% failure rate for another 2 hours.

3. **15:00**: Team considered scaling up Inventory (4 → 12 pods). Rejected: scaling up would
   increase connection pool exhaustion on Postgres, not reduce it. Correct call.

4. **15:05**: Team considered rolling back Inventory v2.4.1. Rejected at first because "the
   deployment was healthy." Eventually performed at 15:08 for different reasons (belt-and-
   suspenders while index was building). Rollback had no effect on query time — the migration
   that created the unindexed table is not rolled back by the deployment rollback.

---

## What Resolved the Incident

**Primary resolution**: Adding the missing index on `batch_reservations.created_at`.
This fixed the Inventory Postgres slow query, which fixed Inventory response latency,
which allowed Orders circuit breaker to close, which restored checkout.

**Secondary mitigation (limits future blast radius)**: Circuit breaker added to Orders → Inventory call.

---

## Open Questions at Time of Post-Mortem

1. Why did the v2.4.1 migration not create the index?
2. Why did the staging environment not catch the slow query?
3. Why did four services have no circuit breakers configured as of 2024-09-14?
4. Should the connection pool on Inventory be sized independently of its Postgres pool?
5. Was the Payments false positive alert actionable? Did it delay diagnosis?
MDEOF

cat > "$WORK/analysis.md" << 'MDEOF'
# My Analysis

## Root Cause
(write your answer here)

## Contributing Factor 1
(write your answer here)

## Contributing Factor 2
(write your answer here)

## Contributing Factor 3
(write your answer here)

## Architectural Remedy 1
(write your answer here)

## Architectural Remedy 2
(write your answer here)
MDEOF

cat > "$WORK/answers.md" << 'MDEOF'
# Answers: Merkato Payment Cascade Post-Mortem

---

## Root Cause

**A missing index on the `batch_reservations` table, introduced by the v2.4.1 migration.**

The deployment at 14:17 ran a schema migration that created the `batch_reservations` table
without an index on `created_at`. With 180M existing rows in the reservations history
(from 18 months of data), queries against this table immediately degraded from 8ms to 300–400ms.

This is the trigger. Everything else follows from it.

**Why not the deployment itself?** The deployment added a new endpoint (`/v2/batch-reserve`)
with no changes to existing routes. The existing `/v1/reserve` endpoint's performance
degraded because the migration ran `SELECT * FROM reservations JOIN batch_reservations ...`
without the index on the query path of the new join.

**Why not the Postgres slow query?** The slow query *is* the root cause expressed as a symptom.
"Missing index" is the more precise statement.

---

## Contributing Factor 1: No Circuit Breakers on Any Service-to-Service Call

As of 2024-09-14, none of the four services had a circuit breaker configured.

Without a circuit breaker on the Orders → Inventory call:
- Orders retried immediately on 503s (no backoff, 3 retries each)
- 500 req/s × 3 retries × 30s timeout = 45,000 goroutines blocked
- Orders memory exhausted, OOMKill loop begins

With a circuit breaker: after 10 seconds and 50% error rate, Orders would have tripped
the breaker, failed-fast (returning immediate errors to customers), and held at 1.2GB memory.
The OOMKill cascade would not have happened.

**Blast radius of missing circuit breaker**: took Orders from "degraded" to "completely down."

---

## Contributing Factor 2: Synchronous Fan-Out — Orders Calls Inventory and Payments In-Line

The checkout critical path is:
`Customer → Orders (sync) → Inventory (sync) → Payments (sync)`

A failure in Inventory blocks the Orders goroutine for the full retry window (90 seconds max).
This is synchronous fan-out: a slow downstream holds a resource in every upstream service.

If Orders had used asynchronous reservation (reserve inventory via queue, confirm via callback),
the Inventory slowdown would have increased checkout latency slightly, not exhausted Orders memory.

Alternatively: a timeout of 2s (not 30s) with no retries on the synchronous path would have
limited blast radius. The 30s timeout × 3 retries = 90s max hold is what filled the connection pool.

---

## Contributing Factor 3: Inventory Connection Pool (20) Smaller Than Orders Connection Pool (100 × 8 pods = 800)

Orders had 8 pods × 100 connections each = 800 potential connections to Inventory.
Inventory accepted a maximum of 20 connections.

When Orders began retrying aggressively, it exhausted Inventory's connection pool in
under 30 seconds (14:24:15), converting a "slow" Inventory into a "completely unavailable"
Inventory. This made the outage total rather than partial.

Proper sizing: Inventory's connection pool should be at least as large as the maximum
concurrent requests it expects from upstream services. Or: upstream services should have
a connection pool limit to any single downstream that is ≤ downstream's total capacity.

**This is the "fan-in" problem**: 800 upstream connections → 20 downstream connections
creates a 40:1 compression ratio that immediately exhausts any resource limit.

---

## Architectural Remedy 1: Circuit Breakers on All Synchronous Service-to-Service Calls

Add circuit breakers to every synchronous HTTP/gRPC call between services.

Configuration for Orders → Inventory:
- Error rate threshold: 30% over a 10-second rolling window
- Recovery timeout: 15 seconds (probe with single request)
- Half-open: allow 1 request through; if it succeeds, close the circuit

Effect: Within 10 seconds of Inventory degradation, Orders would have tripped the
circuit breaker and begun fail-fast behavior. No goroutine accumulation. No OOMKill.
Customers would have seen "checkout temporarily unavailable" (503) with immediate responses
rather than 90-second timeouts.

---

## Architectural Remedy 2: Schema Migrations Must Be Reviewed for Query Plan Impact

Implement pre-production query plan analysis as a required CI step:

1. **Staging data parity**: staging must have a dataset representative in size (≥10% of prod
   row count, ideally 100%). A 180M-row table behaves very differently from a 1,000-row test table.
2. **Migration linting**: CI runs `EXPLAIN ANALYZE` on all queries in the new migration
   against the staging dataset and fails if any query produces a sequential scan on a table
   with >100K rows.
3. **Index-first migration strategy**: create the index first (before deploying new code),
   then deploy. This ensures the index exists before any query uses it.

A secondary benefit: this would have caught that the index was missing before v2.4.1 was
promoted to production.

---

KUBE{postmortem_cascading_failure_blast_radius}
MDEOF

echo
echo "Work directory : $WORK"
echo
echo "Task           : read postmortem.md, fill in analysis.md."
echo "                 When done: cat $WORK/answers.md"
echo
echo "Verify         : submit the flag to the platform"
