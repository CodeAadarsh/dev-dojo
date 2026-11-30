# Challenge 11 — Metastable Recovery: Load Shedding Under Thundering Herd

**Difficulty: Insane.** This is the hardest challenge in the course.

Production, 2:47am. Your on-call pager fires: "API error rate >50%, P99 >10s". You SSH in. The service is responding but slowly — it's not dead, it's drowning. The dashboards show:

- Request arrival rate: 2,000 req/s (normal: 1,000 req/s)
- Inflight requests: 3,000 (normal: 500)
- Retry rate: 1.8 retries per request (should be 0.1)
- CPU: 95%
- Error rate: 65%

The system is in a **metastable failure**: the high error rate causes clients to retry, the retries add more load, the extra load causes more errors, the extra errors cause more retries. The original trigger (a brief DNS hiccup 3 minutes ago) is long gone. The system is self-sustaining its own collapse.

Your job: implement the recovery mechanisms in the simulator.

## Mission

Implement three mechanisms in `resilience.py`:
1. `AdaptiveRateLimiter` — rejects excess requests with 429 when inflight count exceeds limit
2. `ExponentialBackoff` — a client-side backoff with jitter (no thundering herd)
3. `MetastableSimulator.run()` — wire them together and show recovery within 30 simulated seconds

### What `verify.sh` checks

1. Without any mitigation: system stays metastable (throughput < 20% at t=30)
2. With `AdaptiveRateLimiter` only: some improvement but still degraded
3. With `ExponentialBackoff` only: some improvement but spiky
4. With BOTH: system recovers to ≥ 70% throughput within 30 simulated seconds
5. Backoff must have jitter: standard deviation of retry delays > mean * 0.2 (not all clients retry at same time)
6. Rate limiter must be adaptive: limit decreases when error rate is high, increases when healthy

## Setup

```bash
bash courses/course-39-distributed-systems/challenges/11-metastable-recovery/setup.sh
cd ~/.kube-dojo-work/course-39/11-metastable-recovery
python3 -m venv .venv && . .venv/bin/activate && pip install pytest
.venv/bin/pytest tests/ -v
```

## Why This Is Insane

There is no single correct solution. The challenge requires you to understand the feedback loops:

```
High error rate
      │
      ▼
Clients retry (backoff needed here)
      │
      ▼
More requests arrive
      │
      ▼
Service overloaded → more errors (rate limiting needed here)
      │
      └──────────────────────────────► (loop)
```

Breaking the loop requires BOTH mechanisms working together:
- **Rate limiting** prevents the service from accepting more than it can handle
- **Jitter** ensures retrying clients don't all retry at the same second (smooths the retry wave)

The adaptive rate limiter must increase its limit as the service recovers — a fixed limit that's too conservative prevents recovery even after the original trigger is gone.

## Key Parameters

```
Normal operation:
  Requests/s:    1000
  Service time:  10ms (100 req/s capacity per worker, 10 workers)
  Inflight cap:  500
  Error rate:    2%

Metastable initial state:
  Requests/s:    2000 (high, due to retries)
  Inflight:      3000
  Error rate:    65%

Recovery target (at t=30s):
  Throughput:    ≥ 70% of normal (700 req/s successfully processed)
```
