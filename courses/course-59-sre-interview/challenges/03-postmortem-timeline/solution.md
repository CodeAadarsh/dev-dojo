# Solution — Postmortem Timeline Reconstruction

## Sorted Timeline

After sorting the incident_log.txt by UTC timestamp:

```
03:14:00 — payments-service v2.4.1 deployed to production
03:17:12 — PROMETHEUS: PaymentSuccessRateLow fires (8.2% error rate)
03:17:40 — Alice acknowledges, notes Redis connection refused errors
03:19:03 — Alice declares Sev-2
03:19:50 — 500 errors on POST /v1/payments — session validation failing
03:21:00 — Bob takes IC
03:22:00 — Redis: OOM, maxmemory reached, eviction starts
03:23:00 — payments-service: Redis connection refused
03:26:00 — payments-service: Redis connection refused (continuing)
03:29:00 — RedisCommandTimeoutException: connection pool exhausted
03:31:15 — RedisCommandTimeoutException: pool still exhausted
03:33:00 — Carlos: DB is fine, not the database
03:35:00 — Bob assigns Alice to investigate Redis pool, Carlos to check bank API
03:38:30 — PROMETHEUS: PaymentSuccessRateLow resolves (after some partial recovery?)
03:40:00 — Redis: 2.8M keys evicted in 60s. Memory at 99.8%
03:43:00 — Redis: payment-session keys = 847 (normal: ~50,000). Mass expiry detected.
03:45:00 — Alice: root cause confirmed, initiating rollback
03:47:22 — ROOT CAUSE ENTRY: TTL changed from 3600s to 36s, cache stampede
03:50:10 — Redis pool stats normal (rollback stabilizing)
03:52:00 — Alice: rollback complete, v2.4.0 at 100%
03:55:00 — PROMETHEUS: RedisConnectionPoolExhausted resolves
04:02:00 — Rollback deploy complete
04:12:00 — Incident closed
```

## Root Cause

The entry at `03:47:22 UTC` contains the flag:

```
CAUSE IDENTIFIED — v2.4.1 changed Redis TTL for payment-session keys from 3600s to 36s
(10x reduction, typo in config). With 50K active sessions, all keys expired simultaneously
within 36s of deploy, causing a cache stampede that exhausted Redis memory, triggered mass
eviction, and collapsed the connection pool.
Flag: KUBE{root_cause_at_03_47_22_cache_eviction_storm}
```

## Command to Find It

```bash
grep "KUBE{" ~/.kube-dojo-work/sre-interview/03-postmortem-timeline/incident_log.txt
```

## Lessons

1. TTL changes deserve a dedicated review step — a 10x reduction in TTL on a high-traffic key space can cause a stampede.
2. The symptom was Redis OOM → connection pool exhaustion → 500s. The deploy correlation was visible immediately but the root cause (TTL) required reading the Redis key count drop.
3. MTTR: 38 minutes from alert to mitigation (rollback). Root cause discovered 30 minutes in.
