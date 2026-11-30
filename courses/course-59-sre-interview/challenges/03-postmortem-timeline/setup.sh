#!/usr/bin/env bash
set -euo pipefail

WORK_DIR="$HOME/.kube-dojo-work/sre-interview/03-postmortem-timeline"

echo "==> Setting up: Postmortem Timeline Reconstruction"

mkdir -p "$WORK_DIR"

# Write the incident log — intentionally shuffled
# Root cause is at 03:47:22 UTC — cache eviction storm caused by TTL misconfiguration
cat > "$WORK_DIR/incident_log.txt" << 'LOGEOF'
[2026-11-15 04:12:00 UTC] [SLACK #incident-payments-20261115] IC Bob: Closing incident. Root cause confirmed and permanent fix tracked in JIRA-4421. Postmortem scheduled for 2026-11-17.
[2026-11-15 03:19:03 UTC] [SLACK #incident-payments-20261115] Alice: Declaring Sev-2. payments-service error rate at 8.2%, opening incident bridge now.
[2026-11-15 03:38:30 UTC] [PROMETHEUS] RESOLVED: PaymentSuccessRateLow — error rate back to 0.1%, below 1% threshold
[2026-11-15 03:14:00 UTC] [DEPLOY] payments-service v2.4.1 deployed to production. Rollout: 100%. Deployer: ci-system.
[2026-11-15 03:17:12 UTC] [PROMETHEUS] FIRING: PaymentSuccessRateLow — error_rate=8.2% threshold=1% for=5m job=payments-service
[2026-11-15 03:33:00 UTC] [SLACK #incident-payments-20261115] Carlos (DBA): Checked DB — connections normal, query times fine. Not the database.
[2026-11-15 03:21:00 UTC] [SLACK #incident-payments-20261115] Bob: Taking IC. Alice stay as SME on app layer. Carlos join as DB SME.
[2026-11-15 03:50:10 UTC] [APPLOG] payments-service: INFO — Redis connection pool stats: active=8/100, idle=92, wait_queue=0
[2026-11-15 03:52:00 UTC] [SLACK #incident-payments-20261115] Alice: Rollback complete. v2.4.0 at 100%. Watching error rate.
[2026-11-15 03:17:40 UTC] [SLACK #incident-payments-20261115] Alice: Acknowledge. Investigating payments-service. Error logs showing redis connection refused.
[2026-11-15 03:45:00 UTC] [SLACK #incident-payments-20261115] Alice: Root cause confirmed. See app logs at 03:47:22. Initiating rollback.
[2026-11-15 03:29:00 UTC] [APPLOG] payments-service: ERROR — RedisCommandTimeoutException: timeout after 100ms on GET session:usr_* (connection pool exhausted)
[2026-11-15 03:31:15 UTC] [APPLOG] payments-service: ERROR — RedisCommandTimeoutException: timeout after 100ms on GET session:usr_* (connection pool exhausted)
[2026-11-15 03:35:00 UTC] [SLACK #incident-payments-20261115] Bob: Hypothesis A: Redis pool exhaustion. SME Alice investigate. Hypothesis B: downstream bank API slow. Carlos check.
[2026-11-15 03:40:00 UTC] [APPLOG] redis-service: WARN — Evicted 2,847,000 keys in last 60s due to maxmemory-policy=allkeys-lru. Memory at 99.8%.
[2026-11-15 03:23:00 UTC] [APPLOG] payments-service: ERROR — RedisConnectionException: connection refused (pool=payment-session, attempt=1/3)
[2026-11-15 04:02:00 UTC] [DEPLOY] payments-service v2.4.0 rollback complete. 100% traffic on v2.4.0.
[2026-11-15 03:47:22 UTC] [APPLOG] payments-service: CAUSE IDENTIFIED — v2.4.1 changed Redis TTL for payment-session keys from 3600s to 36s (10x reduction, typo in config). With 50K active sessions, all keys expired simultaneously within 36s of deploy, causing a cache stampede that exhausted Redis memory, triggered mass eviction, and collapsed the connection pool. Flag: KUBE{root_cause_at_03_47_22_cache_eviction_storm}
[2026-11-15 03:26:00 UTC] [APPLOG] payments-service: ERROR — RedisConnectionException: connection refused (pool=payment-session, attempt=1/3)
[2026-11-15 03:43:00 UTC] [APPLOG] redis-service: INFO — Key count by prefix: payment-session:* = 847 keys (normal: ~50000). Massive key expiry detected.
[2026-11-15 03:19:50 UTC] [APPLOG] payments-service: ERROR — 500 Internal Server Error on POST /v1/payments — upstream: session validation failed
[2026-11-15 03:55:00 UTC] [PROMETHEUS] RESOLVED: RedisConnectionPoolExhausted — pool utilization back to 8%
[2026-11-15 03:22:00 UTC] [APPLOG] redis-service: ERROR — Out of memory: used_memory=512MB maxmemory=512MB. Starting eviction.
LOGEOF

echo ""
echo "==> Setup complete."
echo "    Incident log: $WORK_DIR/incident_log.txt"
echo ""
echo "    Read the log, sort events chronologically, trace the causal chain."
echo "    The flag is embedded in the root cause discovery entry."
echo ""
echo "    Hint: grep for KUBE{ in the log file once you identify the root cause entry."
