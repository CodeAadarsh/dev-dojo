# Solution — Design a Distributed Rate Limiter

The flag is `KUBE{distributed_limit_trades_accuracy_for_speed}`.

---

## Capacity (derived)

```
Active API keys           = 10 000 000
Rate limit                = 1 000 req/s per key
Total request rate        = 500 000 req/s across 50 pods = 10 000 req/s per pod

Sliding-window-log memory:
  State per key = up to 1 000 timestamps × 8 bytes = 8 000 bytes/key
  10M keys × 8 KB = 80 GB Redis memory — infeasible (exceeds typical Redis instance)

Sliding-window-counter memory:
  State per key = 2 counters × 8 bytes + key overhead ~40 bytes = ~100 bytes/key
  10M keys × 100 bytes = 1 GB Redis memory — feasible (single Redis instance or small cluster)

Redis ops/sec (pure round-trip, no local cache):
  500 000 req/s × 1 Redis Lua EVALSHA = 500 000 ops/sec
  Redis single-node max: ~500 000–1 000 000 simple ops/sec → 1 Redis primary is sufficient
  Add Redis Cluster (3 shards) for HA and to handle burst headroom.

Redis ops/sec (with local cache, batch size N=10):
  500 000 / 10 = 50 000 Redis ops/sec — 10× reduction, significant headroom.

Latency budget:
  Pure Redis: 0.5ms Redis round-trip + ~0.1ms overhead = 0.6ms per request → within 1ms budget
  BUT: tail latency — Redis at p99.9 may be 2–3ms. With a local cache, only 1 in 10 requests
  hits Redis, so the p99 of the check is dominated by the 90% fast-path (< 0.05ms local lookup).
```

---

## Algorithm Choice

### Why sliding-window-log fails at this scale

The sliding-window-log stores a sorted set (by timestamp) of every request in the current window:

```
Per-key state: sorted set of timestamps
  redis.zadd("rl:key123", time, time)         # O(log N) insert
  redis.zremrangebyscore("rl:key123", 0, now-window)  # O(log N + M) evict old entries
  redis.zcard("rl:key123")                    # O(1) count

Memory at steady state:
  limit = 1 000 req/s, window = 1s
  set size = up to 1 000 entries per key
  per-key memory = 1 000 × 8 bytes = 8 KB
  10M keys × 8 KB = 80 GB

80 GB exceeds the memory of a typical Redis node (64–128 GB) with no headroom for
overhead, replication, or other keyspace. The log approach is O(requests_in_window)
per key — fundamentally unscalable for this problem.
```

### Sliding-window-counter: the O(1) alternative

The sliding-window-counter maintains only two counters: the current window count and the previous window count. The rate estimate blends them:

```
rate = prev_count × (1 - elapsed_fraction) + curr_count

Where:
  elapsed_fraction = time elapsed since current window start / window_size

Example (window = 1s, limit = 1 000, at t = 0.3s into the current window):
  prev_count = 700 (previous 1s window saw 700 requests)
  curr_count = 150 (current window has seen 150 requests so far)
  rate = 700 × (1 - 0.3) + 150 = 700 × 0.7 + 150 = 490 + 150 = 640 req/s
  640 < 1 000 → allow

Memory per key: 2 counters × 8 bytes + key string ~40 bytes ≈ 100 bytes/key
10M keys × 100 bytes = 1 GB — fits in one Redis instance.
```

**Worst-case error bound:** The sliding-window-counter assumes requests in the previous window were uniformly distributed. The maximum over-count at any instant is bounded by `limit / (window_duration × 2)`. For a 1s window and 1 000 req/s limit, the maximum over-count is 500 — meaning a client could momentarily exceed the limit by up to 50% at the window boundary. For most APIs this is acceptable; for security-critical limits, use a 100ms window (reduces max over-count to 50).

### Token bucket comparison

A token bucket is mathematically equivalent to a continuous-rate sliding-window-counter when the refill is per-millisecond. The choice is implementation preference:

| Property | Sliding-window-counter | Token bucket |
|----------|----------------------|--------------|
| State in Redis | 2 integers | 1 float + 1 timestamp |
| Burst semantics | Bounded by prev+curr blend | Explicit burst_cap field |
| Clock sensitivity | Low (window key is stable) | Medium (must track last_refill_time) |
| Complexity | Low | Low |

Prefer sliding-window-counter for Redis implementations (integer arithmetic, no float precision issues). Prefer token bucket for in-process implementations (explicit burst_cap is easier to reason about operationally).

---

## Distribution

### The race condition in naive implementations

```
# Broken: non-atomic read-modify-write across two Redis commands
count = redis.GET("rl:{api_key}:{window}")
if count < limit:
    redis.INCR("rl:{api_key}:{window}")
    return ALLOW
return DENY
```

Race: two pods read `count=999` simultaneously. Both see it as below `limit=1000`. Both increment. Count becomes 1001 — 1 over the limit. For strict limits (payment APIs, SMS send) this is a correctness violation.

### Lua script: atomic check-and-increment

Redis Lua scripts execute atomically — no other Redis command can run between statements. This eliminates the race:

```lua
-- Sliding-window-counter check-and-increment (atomic)
-- KEYS: [curr_key, prev_key]
-- ARGV: [limit, window_ms, now_ms]

local limit       = tonumber(ARGV[1])
local window_ms   = tonumber(ARGV[2])
local now_ms      = tonumber(ARGV[3])

local curr_window = math.floor(now_ms / window_ms) * window_ms
local elapsed     = (now_ms % window_ms) / window_ms

local prev_count  = tonumber(redis.call('GET', KEYS[2]) or 0)
local curr_count  = tonumber(redis.call('GET', KEYS[1]) or 0)

local rate = prev_count * (1 - elapsed) + curr_count

if rate >= limit then
    return {0, rate}   -- deny; return current rate
end

local new_count = redis.call('INCR', KEYS[1])
redis.call('PEXPIRE', KEYS[1], window_ms * 2)  -- TTL = 2× window to cover the prev reference
return {1, rate}  -- allow; return current rate
```

**Key design for Redis Cluster:** The two window keys for the same API key must land on the same shard for the Lua script to work (Lua scripts can only access keys on a single shard). Use hash tags:

```
curr_key = "rl:{api_key_hash}:curr:{window_start_ms}"
prev_key = "rl:{api_key_hash}:prev:{window_start_ms - window_ms}"
```

The `{api_key_hash}` portion (the hash tag between `{` and `}`) determines the hash slot. Both keys share the same hash tag → same shard → Lua script works.

### Local approximate cache layer

A pure Redis round-trip (0.5ms) on every request risks blowing the 1ms p99 budget when Redis tail latency spikes to 2–3ms. The local cache reduces Redis calls:

```
Each pod maintains an in-memory token bucket per API key (LRU cache, max 10 000 hot keys):
  local_tokens: int (initially 0)
  last_sync: timestamp

Request handling:
  if local_tokens > 0:
      local_tokens -= 1
      return ALLOW  (fast path: ~0.01ms, no Redis call)
  else:
      # slow path: sync with Redis
      batch = limit × sync_interval  (e.g., 1000 req/s × 0.1s = 100 tokens)
      result = redis.evalsha(script, curr_key, prev_key, limit - batch, ...)
      if result == ALLOW:
          local_tokens = batch - 1  # took 'batch' tokens; used 1 for this request
          return ALLOW
      else:
          return DENY
```

**Accuracy trade-off:** In steady state, pods sync with Redis every 100ms and take 100 tokens. The effective global limit is `limit ± (pod_count × batch_size)`. For 50 pods × 100 tokens/batch = 5 000 token over-commitment possible. This means a client could exceed 1 000 req/s by up to 5 000 req in a 100ms burst before all pods exhaust their local caches and sync. For strict billing or security limits: use pure Redis (no local cache). For latency-sensitive APIs where over-permissiveness is tolerable: use the local cache.

---

## Clock Skew

### How NTP drift affects fixed-window counters

Pod A and Pod B each count requests in fixed 1-second windows keyed by the wall clock:

```
Pod A clock: 09:00:00.000 (reference)
Pod B clock: 09:00:00.010 (10ms ahead — typical NTP drift between sync cycles)

Window key computation: floor(wall_clock_ms / 1000)
  Pod A: floor(09:00:00.000 / 1000) = key "09:00:00"
  Pod B: floor(09:00:00.010 / 1000) = key "09:00:00" (same, within window)

At the boundary (t = 09:00:01.000 by Pod A's clock):
  Pod A: creates new key "09:00:01" for the new window
  Pod B: still at 09:00:00.990 by its clock — still counting to "09:00:00"

For 10ms, Pod A and Pod B are using DIFFERENT Redis keys for what should be
the same window. The global count is split across two keys.
Result: a client sending 1000 req/s through both pods could have 500 counted
in "09:00:00" and 500 in "09:00:01" during the 10ms straddle.
```

**Minimum safe window size:** For fixed-window to be reliable, the window must be >> clock_skew. At 10ms NTP drift, a 1-second window has ≤ 1% boundary exposure (10ms of a 1000ms window). A 10ms window would have 100% exposure — entirely unreliable.

Rule of thumb: **window_size ≥ 100 × max_clock_skew**.

### Why sliding-window-counter is more robust

The sliding-window-counter key is `floor(now_ms / window_ms) × window_ms` — the same as fixed-window for the key name. So it has the same NTP sensitivity for key boundaries.

**BUT:** The sliding-window-counter's rate formula blends across the boundary continuously. Even if two pods straddle the boundary (using different curr/prev keys for 10ms), the blended rate estimate converges to the correct value within one window period. The fixed-window counter resets abruptly to 0 at the boundary — the sliding version never resets, only blends.

### Monotonic clock vs wall clock

```
Use CLOCK_REALTIME (wall clock, NTP-synchronized) for the Redis key timestamp.
  → This is what other pods use; all pods agree on the window key.
  → NTP drift affects the key boundary (10ms window straddle, analyzed above).

Use CLOCK_MONOTONIC for duration measurements within a pod:
  → Measuring how long a Redis call took (latency budget enforcement).
  → Measuring sync_interval (time since last local cache sync).
  → CLOCK_MONOTONIC never jumps backward (NTP corrections do not affect it).
  → DO NOT use for Redis keys — it diverges between pods (each pod's
    monotonic clock starts at a different epoch: boot time + uptime).
```

The danger of using CLOCK_MONOTONIC for Redis keys: two pods with different boot times have monotonic timestamps 50 000 seconds apart. They would never share a window key — each pod effectively rate-limits independently, back to the broken per-pod design.

---

## Degradation

### The 99.9% SLA math

Redis at 99.9% availability = 8.7 hours downtime per year.

```
During those 8.7 hours, 500 000 req/s × 8.7 × 3600s = 15.66 billion requests arrive.
If fail-closed: all 15.66B requests are rejected → major outage.
If fail-open: all 15.66B requests are allowed → potential DoS or cost overrun.
If local fallback (per-pod limit = global_limit / pod_count):
  1 000 req/s / 50 pods = 20 req/s per pod
  Protects against DoS (burst is limited to 50 × 20 = 1 000 req/s globally).
  Risk: if pods autoscale to 200 during the outage, effective limit is 4 000 req/s.
```

### Fail-open

**Definition:** When Redis is unreachable, allow all requests (no rate limiting enforced).

**When to use:** For latency-sensitive APIs where user-facing errors (429) are more damaging than occasional abuse. E.g., a consumer app where dropping legitimate traffic during a Redis outage causes user churn.

**Risk:** A DoS attack during a Redis outage passes through unthrottled.

### Fail-closed

**Definition:** When Redis is unreachable, reject all requests.

**When to use:** For security-critical APIs (e.g., password reset, SMS verification) where over-permissiveness is a security violation. The service is down during Redis outages — which is acceptable because the alternative is an open attack surface.

**Risk:** 100% error rate for legitimate traffic during Redis downtime.

### Local fallback (recommended for this design)

**Definition:** When Redis is unreachable, switch to per-pod in-memory counters with a reduced per-pod limit.

```
Local fallback limit per pod = global_limit / expected_pod_count / safety_factor
  = 1 000 / 50 / 2 = 10 req/s per pod

This tolerates 2× autoscaling without exceeding the global limit.
```

Circuit breaker triggers local fallback:
```
if redis_latency_p99 > 5ms for 10 consecutive requests:
    switch to local fallback
    alert on-call
    retry Redis health check every 5 seconds
if Redis health check passes for 3 consecutive checks:
    drain local counters
    switch back to Redis
```

**Why 5ms circuit breaker threshold?** The latency budget is 1ms p99. A single Redis call at 5ms p99 (slow Redis) blows the budget even without network variance. Switching to local fallback at 5ms p99 keeps p99 within budget while Redis recovers.

### Shadow mode (pre-production tuning)

Before enforcing a new limit, run in shadow mode:
1. Rate-limit check runs against Redis (or local fallback)
2. The check result is **logged but not enforced** — all requests pass
3. Observe: what % of requests would have been blocked at this limit?
4. Tune the limit until the false-positive rate is acceptable before enforcement

Shadow mode is a standard practice at Stripe, Cloudflare, and AWS API Gateway for rate limit changes on live traffic.

---

## Architecture summary

```
  Client Request → API Gateway Pod N (of 50)
                       |
              ┌────────────────────────────────────────┐
              │  Rate Limit Check                       │
              │                                         │
              │  1. Hash key: api_key → bucket (0–9999) │
              │  2. Check local LRU cache:               │
              │     if local_tokens > 0: fast path       │  < 0.1ms
              │     else: Redis EVALSHA (Lua script)     │  ~0.5ms
              │  3. Circuit breaker:                     │
              │     if Redis p99 > 5ms: local fallback   │
              │  4. Return ALLOW or DENY (HTTP 429)      │
              └────────────────────────────────────────┘
                            |
                   Redis Cluster (3 shards)
                   Hash tags: {api_key} → shard assignment
                   Keys: "rl:{api_key}:curr:{window}" "rl:{api_key}:prev:{window}"
                   TTL: 2 × window_size (auto-cleanup)
```

---

## Failure modes

| Scenario | Effect | Protection |
|----------|--------|------------|
| Redis primary fails | Failover to replica | Redis Sentinel / Cluster automatic failover, < 30s |
| Redis latency spike (p99 > 5ms) | Requests wait for Redis | Circuit breaker switches to local fallback |
| NTP clock jump on a pod | Window key mismatch for 10ms | Sliding-window blend absorbs the error |
| Pod autoscale (50 → 200 pods) | Local fallback limit is too generous | Re-compute per-pod limit on scale event; use dynamic config |
| Redis memory OOM | Evicts rate limit keys | Use `maxmemory-policy allkeys-lru`; size Redis at 2× expected keyspace |
| Lua script blocked by BUSY | EVALSHA returns BUSY if Redis is processing a slow command | Set `lua-time-limit 100`ms; monitor SLOW LOG |

---

## What a staff engineer pushes back on

1. **"Can't we just use sticky sessions — route each API key to the same pod?"** — Yes, with an L7 load balancer using `hash(api_key) mod N` routing. This eliminates the need for Redis entirely. But it fails when pods restart or autoscale (the routing table changes, breaking the mapping), and it creates hotspots (a single high-traffic key hits one pod exclusively). Redis-based coordination is strictly more robust for a pod-autoscaling environment.

2. **"Let's use a distributed counter with eventual consistency (DynamoDB, Cassandra)."** — Eventual consistency means two pods can both read a stale count and both allow requests over the limit. For strict rate limiting, you need linearizable reads — which Cassandra's SERIAL consistency and DynamoDB's conditional writes can provide, but at 5–15ms latency. Redis (same-DC) at 0.5ms is the right tool for this latency budget.

3. **"The local cache introduces inaccuracy — that's unacceptable for billing."** — Correct. For billing-critical limits (e.g., enforcing a paid tier's API quota), use pure Redis with no local cache. The 0.5ms round-trip is within the 1ms budget for billing calls, which are typically less latency-sensitive than user-facing API calls. The local cache is for high-volume, latency-sensitive APIs where ±5% over-permissiveness is acceptable.

4. **"We should use a service mesh / Envoy for rate limiting, not application code."** — Envoy's global rate limit service (backed by Redis) uses the exact same sliding-window-counter + Redis Lua pattern described here. Using it means you don't write the rate-limiter code yourself. But you still need to understand this design to configure the Envoy rate-limit service correctly and to know what to do when it falls over.
