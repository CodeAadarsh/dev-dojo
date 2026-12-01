# Solution — SRE System Design Rubric

## design_doc.md

```markdown
# Payment Gateway — 99.99% at 1M TPS

**Author:** SRE Candidate  
**Date:** 2026-11-30

## Capacity Planning

Traffic:
- Peak TPS: 1,000,000 req/s
- Average TPS: ~300,000 req/s (peak is 3× average)
- Request payload: 500 bytes average
- Peak ingress: 1M × 500 bytes = 500 MB/s write throughput

Storage (10-year retention):
- Events per transaction: 5 state transitions
- Event size: 100 bytes
- Daily transactions at average load: 300K × 86,400 = 25.9B
- Annual: 9.4T events
- 10-year raw: 9.4T × 100 bytes = 940 TB
- Compressed (3:1): 313 TB
- Replicated (3×): 940 TB total provisioned storage

Compute:
- Initiation layer: 500 pods × 2000 req/s = 1M TPS at p99 latency < 100ms
- Settlement layer: 50 workers × 20K settlements/s = 1M settlements/s
- Database: 10-shard PostgreSQL cluster, each shard handles 100K writes/s

## Failure Modes

| Failure | User Impact | Mitigation |
|---------|------------|------------|
| Bank API unavailable | Settlement delayed | Circuit breaker → retry queue → user notification |
| DB primary failure | Write path down for <5s | Synchronous replica promotion, RPO = 0 |
| Region outage | 50% of users affected | Anycast DNS failover to secondary region in <30s |
| Fraud service slow | Checkout latency spike | Circuit breaker → risk-scored bypass for low-value txns |
| DDoS / traffic 10× | Degraded experience | Rate limiting per IP/merchant + auto-scaling pre-warmed |

## SLOs

- **Initiation success rate**: 99.9% per 28-day window
- **Settlement completion rate**: 99.99% per 28-day window (SLA-linked)
- **P99 initiation latency**: < 200ms (excluding bank API round-trip)
- **P99 end-to-end latency**: < 500ms
- **Fraud check latency P99**: < 50ms
- **Data durability**: 0 committed transactions lost

## Reliability Mechanisms

- **Idempotency keys**: every payment initiation request requires a client-generated UUID idempotency key; server deduplicates via Redis (TTL 24h)
- **Circuit breakers**: Envoy outlier detection on bank API (5 consecutive errors → 30s ejection), fraud service (3 errors → 10s ejection), notification service (not in critical path, fail-open)
- **Retries**: exponential backoff with jitter, max 4 attempts, 32s cap, deadline propagation
- **Multi-region active-active**: 2 India regions (Mumbai, Hyderabad), consistent hash routing by merchant_id; each region handles its assigned merchants independently
- **Event sourcing**: transaction state machine events written to Kafka, DB consumer processes idempotently, enables replay and audit

## Observability

Golden signals per service:
- **Latency**: P50/P95/P99 histograms, alert if P99 > 300ms for 5m
- **Traffic**: initiation TPS, settlement TPS (track vs. peak capacity)
- **Errors**: success rate by bank/gateway, alert on burn rate > 6× for 6h window
- **Saturation**: DB connection pool %, Kafka consumer lag, Redis memory %

Multi-window burn rate alerts:
- 1h + 5m window, burn rate > 14.4 → Sev-1 page
- 6h + 30m window, burn rate > 6 → Sev-2 page

Distributed tracing: 100% sampled for failed transactions, 1% for success (Tempo)

Dashboards: per-bank API latency/error rate, real-time fraud score distribution, per-merchant SLO status
```

## Run unlock_hints.sh

```bash
bash ~/.kube-dojo-work/sre-interview/08-sre-system-design-rubric/unlock_hints.sh
```
