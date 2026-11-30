# Solution: Production Post-Mortem Analysis

## Root Cause

**Missing index on `batch_reservations.created_at`** introduced by the v2.4.1 schema migration.

The key diagnostic step: compare the deployment log (14:17) with the first alert (14:19). The 2-minute gap between deployment completion and first alert matches query latency degradation under load — not a code bug. The database slow query at 14:19 is the first observable symptom; the missing index is the cause.

**Why the red herring works**: the deployment log says "new `/v2/batch-reserve` endpoint, no changes to existing routes." Engineers naturally assume existing routes can't have been broken. But the migration created a new table that the existing `/v1/reserve` query joined against, without an index.

## Three Contributing Factors

**Factor 1 — No circuit breakers (the amplifier)**
Without circuit breakers, Orders retried Inventory calls for up to 90 seconds each (30s timeout × 3 retries). At 500 req/s arrival, this created 45,000 blocked goroutines, exhausted memory, and triggered OOMKill cascades. A circuit breaker tripping at 30% errors over 10 seconds would have converted this from "cascade" to "graceful degradation."

**Factor 2 — Synchronous fan-out on the checkout critical path**
Every checkout request held an Orders goroutine for the entire duration of the Inventory and Payments calls. Asynchronous reservation patterns (or tight timeouts of 2–3s) would have bounded the resource hold to milliseconds.

**Factor 3 — Mismatched connection pool sizing (800 upstream : 20 downstream)**
Orders had 8 × 100 = 800 potential connections to Inventory; Inventory accepted 20. This 40:1 compression ratio meant that when Orders began retrying aggressively, the connection pool exhausted in 30 seconds — converting "slow Inventory" into "completely unavailable Inventory."

## Two Architectural Remedies

**Remedy 1 — Circuit breakers on all sync service-to-service calls**
Specifically: Orders → Inventory with 30% error threshold / 10s window / 15s recovery. This was implemented reactively (14:40) but should have been standard from the start.

**Remedy 2 — Migration CI: query plan analysis against production-sized staging data**
Run `EXPLAIN ANALYZE` on all queries affected by a migration against ≥10% of production row count. A sequential scan on a 180M-row table is caught immediately in CI rather than in production under load.

## Diagnostic Reasoning Walkthrough

```
14:17 — deployment
14:19 — Inventory Postgres slow (2 min later = data-related, not code path)
14:21 — Inventory response latency 300–400ms (cascades upward from here)
14:23 — Orders errors start (Inventory slowness hitting Orders' timeout)
14:24 — Inventory connection pool exhausted (800 upstream : 20 pool)
14:25 — Orders OOMKill (goroutines accumulating at 90s hold time)

Hypothesis A: "missing index caused slow query" → consistent with all timestamps
Hypothesis B: "v2.4.1 code bug in /v1/reserve" → ruled out by code diff (no changes)
Hypothesis C: "Payments failure caused Orders failure" → ruled out by timeline (Payments alarm is after Orders alarm)
```

The Payments alarm at 14:26 is a false positive (division by zero in alert query). This is a classic cascading diagnosis mistake: the false alarm fires loudly, engineers pivot to investigating Payments, wasting investigation time.
