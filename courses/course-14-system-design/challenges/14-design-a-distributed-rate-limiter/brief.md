# Design a Distributed Rate Limiter

A post-mortem lands on your desk. Last Tuesday, a single misconfigured client
sent 850 requests/second against your public API (limit: 100 req/s per API key).
The gateway's rate limiter — a pod-local in-memory token bucket — counted
requests per pod. With 10 pods, the client's 850 req/s looked like only
85 req/s to each pod. The API was degraded for 23 minutes before the
per-pod counter was high enough to trigger a block. Your system was broken:
the rate limit was 10× too permissive because state was not shared.

You are redesigning the rate limiter so limits are enforced globally across
all pods, with the right algorithm, with correct behavior under clock skew,
and with a plan for what happens when the coordination store goes down.

## Context

Challenge 04 (rate-limiter-design) covered picking the *right algorithm* for
a single-node setup with shared Redis. This challenge goes deeper:

- How do you implement the winning algorithm correctly with Redis as shared state?
- How does clock skew between pods invalidate fixed-window counters?
- When does a local approximate cache pay off over a pure Redis-round-trip design?
- What is the fail-open vs fail-closed trade-off, and which do you choose?

`setup.sh` creates a work directory:

```
~/.kube-dojo-work/14-design-a-distributed-rate-limiter/
└── design.md    # fill every required section
```

## Scale targets

Design for a mid-tier API gateway:

| Parameter | Value |
|-----------|-------|
| API pods (stateless) | 50 |
| Active API keys | 10 000 000 |
| Rate limit | 1 000 req/s per key (burst: 3 000 req/s for 1s) |
| Request rate (total) | 500 000 req/s across all pods |
| p99 overhead per request | ≤ 1 ms (the rate-limit check must not add perceptible latency) |
| Redis round-trip | ~0.5 ms (same-DC) |
| Clock skew between pods | Up to 10 ms (NTP-synchronized Linux hosts) |
| Redis availability SLA | 99.9% (8.7h downtime/year) |

## Functional Requirements

1. **Global enforcement** — the per-key limit is enforced across all pods. A key
   sending 1 000 req/s through 50 pods must be blocked, not just one that sends
   20 req/s through every pod.
2. **Burst handling** — a key that has been quiet for 5 seconds should be allowed
   a short burst up to the burst cap; it must not accumulate unlimited tokens.
3. **Algorithm accuracy** — no boundary spike (a client cannot double the limit
   by straddling a window boundary).
4. **Low overhead** — the check must add ≤ 1 ms p99 to request latency.
5. **Graceful degradation** — when the coordination store is unavailable, the
   system does not hard-fail every request; a defined fallback policy applies.

## Non-Functional Requirements

| Property | Target |
|----------|--------|
| Consistency | Approximate (some over-counting at window boundaries is acceptable; zero per-key hard-fail is not) |
| Latency overhead | ≤ 1 ms p99 |
| Memory per key | ≤ 100 bytes in the coordination store |
| Availability | Rate limit checks must pass (possibly at reduced accuracy) even when Redis is unreachable |

## Capacity Estimation

Starting numbers:

| Parameter | Value |
|-----------|-------|
| Active keys | 10 000 000 |
| State per key (sliding-window-counter) | tenant_id key (40B) + counter (8B) + TTL metadata = ~100B |
| Total Redis memory | 10 000 000 × 100B = 1 GB |
| Redis ops/sec | 500 000 req/s × 1 Redis op = 500 000 ops/sec |
| Redis headroom | Redis single node: ~500K ops/sec → need 1 Redis node or 3-shard cluster |

Derive:
- How many Redis round-trips per request with the pure Redis approach vs the local-cache approach?
- What is the memory cost of a sliding-window-log at 10M keys × 1 000 req/s?
- At what request rate does a local approximate cache become necessary to meet the 1 ms p99 budget?

## Mission

Write `design.md` with all five required sections.

### Required sections

| Section heading | What a strong answer covers |
|-----------------|-----------------------------|
| `## Requirements` | Functional + non-functional + capacity derived (ops/sec, memory per key, Redis sizing) |
| `## Algorithm Choice` | Why sliding-window-log fails at this scale; sliding-window-counter implementation; why token bucket is equivalent and when each is preferred |
| `## Distribution` | Redis INCR + EXPIRE atomicity problem; Lua script solution; Redis Cluster partitioning; local approximate cache layer and its accuracy trade-off |
| `## Clock Skew` | How NTP drift affects fixed-window counters; minimum safe window size; why sliding-window algorithms are more robust; monotonic clock vs wall clock |
| `## Degradation` | Fail-open vs fail-closed; local fallback when Redis is unreachable; shadow mode for tuning; the 99.9% Redis SLA math |

### Key design decisions the verifier checks

Your `## Algorithm Choice` or `## Distribution` section must mention **sliding**
(for sliding-window-counter or sliding-window-log).

Your `## Distribution` section must mention **redis** (or lua).

Your `## Clock Skew` section must mention **clock** or **ntp** or **drift** or
**skew**.

Your `## Degradation` section must mention **fallback** or **fail-open** or
**fail-closed** or **local**.

---

## The boundary spike problem in detail

This is why fixed-window rate limiting breaks in production:

```
Limit: 100 req/s. Fixed window: 1 second.
Window N:   [00:00.000, 00:01.000)
Window N+1: [00:01.000, 00:02.000)

Attack:
  00:00.900 → 100 requests (fills window N to its limit)
  00:01.000 → window resets to 0
  00:01.100 → 100 more requests (fills window N+1)

Result: 200 requests in a 200ms span — 10× the actual limit.

The fixed-window counter sees: 100 at [.900, 1.000) + 100 at [1.000, 1.100)
Both windows are within their limit — the counter is correct per window.
But the semantic guarantee (100 req/s max) is violated.
```

A sliding-window algorithm — whether log or counter — does not have this
vulnerability because the window moves continuously rather than resetting.

---

## The sliding-window-log memory problem

The sliding-window-log stores a timestamp for every request in the window:

```
State for key "customer-X" (1 000 req/s limit, 1s window):
  sorted set of timestamps: [1706745600.001, 1706745600.002, ..., 1706745601.000]
  = up to 1 000 timestamps per key

Memory per key:
  1 000 timestamps × 8 bytes each = 8 000 bytes/key
  10 000 000 keys × 8 KB = 80 GB Redis memory

Compare to sliding-window-counter:
  2 counters × 8 bytes = 16 bytes/key
  10 000 000 keys × 16 bytes = 160 MB Redis memory — 500× less

Verdict: sliding-window-log is O(requests_in_window) per key.
         sliding-window-counter is O(1) per key.
```

For 10M keys at 1 000 req/s, the log approach requires ~80 GB of Redis memory
and O(log N) insert/count operations. The counter approach requires ~160 MB and
O(1) operations.

---

## The sliding-window-counter algorithm

```
Window size W = 1 second.
Current window start = floor(now / W) × W.
Previous window start = current_window_start - W.

Counters:
  prev_count: requests in the previous window
  curr_count: requests in the current window
  time_into_window: fraction of W elapsed since current window started

Approximate count in the last W seconds:
  rate = prev_count × (1 - time_into_window/W) + curr_count

If rate >= limit: reject the request.
Else: increment curr_count (atomic) and allow.

Example:
  W = 1s, limit = 100.
  At t = 0.3s into the current window (time_into_window = 0.3s):
    prev_count = 70 (previous window had 70 requests)
    curr_count = 25 (current window so far)
    rate = 70 × (1 - 0.3) + 25 = 70 × 0.7 + 25 = 49 + 25 = 74 req/s
    74 < 100 → allow

This is an approximation: the formula assumes requests in the previous window
were uniformly distributed. The actual error is bounded by ≤ 1/(2 × window_size)
of the limit — mathematically, the worst-case error is 0.5 req at the boundary.
In practice, uniform distribution is a reasonable model for typical API traffic.
```

---

## The dual-write atomicity problem

A naive Redis implementation breaks under concurrency:

```
# Broken: non-atomic read-modify-write
count = redis.GET(key)       # 1. read
if count < limit:
    redis.INCR(key)          # 2. write (gap between 1 and 2!)
    redis.EXPIRE(key, TTL)   # 3. set TTL (another gap!)
    return ALLOW
return DENY

Race: two pods read count=99 simultaneously.
  Pod A: 99 < 100 → INCR (count becomes 100)
  Pod B: 99 < 100 → INCR (count becomes 101) ← over-limit!
```

The fix: use a Redis Lua script. Lua scripts execute atomically in Redis —
no other command can interleave during execution.

```lua
-- Atomic sliding-window-counter check-and-increment
-- Keys: [current_key, prev_key]
-- Args: [limit, window_ms, now_ms]

local limit = tonumber(ARGV[1])
local window_ms = tonumber(ARGV[2])
local now_ms = tonumber(ARGV[3])

local curr_window = math.floor(now_ms / window_ms) * window_ms
local prev_window = curr_window - window_ms

local curr_key = KEYS[1]  -- e.g., "rl:{api_key}:{curr_window}"
local prev_key = KEYS[2]  -- e.g., "rl:{api_key}:{prev_window}"

local prev_count = tonumber(redis.call('GET', prev_key) or 0)
local curr_count = tonumber(redis.call('GET', curr_key) or 0)

local time_into_window = (now_ms % window_ms) / window_ms
local rate = prev_count * (1 - time_into_window) + curr_count

if rate >= limit then
    return 0  -- deny
end

redis.call('INCR', curr_key)
redis.call('PEXPIRE', curr_key, window_ms * 2)  -- TTL = 2× window
return 1  -- allow
```

The Lua script is registered with `SCRIPT LOAD` and called with `EVALSHA`,
avoiding the latency of sending the full script on every request.

---

## Architecture sketch

```
                Client Request
                     |
                     v
              ┌─────────────┐
              │  API Gateway │  (one of 50 pods)
              │  Pod N       │
              └──────┬──────┘
                     |
            ┌────────┴──────────┐
            v                   v
    ┌──────────────┐    ┌──────────────────┐
    │  Local Cache  │    │  Redis Cluster   │
    │  (in-memory)  │    │  (3 shards)      │
    │  TTL: 100ms   │    │  EVALSHA Lua     │
    └──────┬───────┘    └──────────────────┘
           |
    if local token available: skip Redis (fast path)
    if local tokens exhausted: sync with Redis (slow path, once per 100ms per key)

Circuit breaker:
  if Redis latency > 5ms p99: switch to local-only mode
  if Redis unreachable: apply degradation policy (fail-open or fail-closed)
```

## Verify

```bash
bash courses/course-14-system-design/challenges/14-design-a-distributed-rate-limiter/verify.sh
```

All five sections + sliding + redis + clock/skew/ntp/drift + fallback/fail-open/fail-closed → flag printed.
