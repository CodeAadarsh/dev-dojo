#!/usr/bin/env bash
# Plants the "Design a Distributed Rate Limiter" starter into the work directory.
# Idempotent — re-running does not overwrite an existing design.md.
set -euo pipefail

WORK="$HOME/.kube-dojo-work/14-design-a-distributed-rate-limiter"
mkdir -p "$WORK"

if [ ! -f "$WORK/design.md" ]; then
cat > "$WORK/design.md" << 'MDEOF'
# Distributed Rate Limiter Design

<!--
  verify.sh checks:
    1. All five ## headings are present
    2. ## Algorithm Choice or ## Distribution mentions: sliding
    3. ## Distribution mentions: redis OR lua
    4. ## Clock Skew mentions: clock OR ntp OR drift OR skew
    5. ## Degradation mentions: fallback OR fail-open OR fail-closed OR local
  A strong answer explains WHY the sliding-window-counter wins at this scale,
  how to make Redis operations atomic, what clock skew actually breaks, and
  the operational trade-off in your degradation policy.
-->

## Requirements

<!-- Functional:
     - Global enforcement: limits applied across all 50 pods, not per-pod.
     - Burst handling: short bursts above the average rate allowed up to a cap.
     - Algorithm accuracy: no boundary spike (a client cannot double the limit
       by straddling a window boundary).
     - Graceful degradation: system does not hard-fail every request when Redis is down.
     Non-functional: ≤ 1 ms p99 overhead, ≤ 100B per key in Redis.
     Capacity: derive Redis ops/sec, memory for 10M keys, Redis cluster sizing.
     Show why sliding-window-log is not feasible at this scale (memory analysis). -->

## Algorithm Choice

<!-- Compare at scale:
     - Sliding-window-log: O(requests_in_window) memory per key — why this fails at 10M keys × 1000 req/s.
     - Sliding-window-counter: O(1) memory — 2 counters + TTL. How does the approximation formula work?
       rate = prev_count × (1 - time_into_window) + curr_count
       What is the worst-case error bound?
     - Token bucket: equivalent to sliding-window-counter when implemented correctly.
       When would you prefer token bucket over sliding-window-counter?
     Recommendation: which algorithm for this scale and why? -->

## Distribution

<!-- Redis as the coordination store:
     - Why is a naive GET-then-INCR broken under concurrency? (race condition between two pods)
     - How does a Redis Lua script fix this? (atomic execution, no interleave)
     - Show the Lua script pattern (or describe it precisely).
     - Redis Cluster partitioning: how are keys distributed? What is the hash slot scheme?
       Key design: use {api_key} as the hash tag so the two window keys for the same API key
       land on the same shard (required for the Lua script to work).
     Local approximate cache layer:
     - Why does a pure Redis round-trip (0.5ms) on every request risk missing the 1ms p99 budget?
     - How does a local token cache work? (batch-sync: take N tokens from Redis; serve locally
       until exhausted; sync again)
     - What accuracy trade-off does this introduce? -->

## Clock Skew

<!-- NTP-synchronized hosts can have clocks that differ by up to 10ms.
     Fixed-window counters: how does clock skew create a window boundary problem?
     (Pod A thinks the window starts at T=0; Pod B thinks it starts at T=-10ms;
     they are using different Redis keys for the same window.)
     Minimum safe window size: the window size must be >> clock_skew for fixed-window
     to be reliable. At 10ms skew, a 1-second window has 1% boundary error — acceptable.
     But a 10ms window would have 100% boundary error — catastrophic.
     Sliding-window algorithms: how are they more robust to clock skew than fixed-window?
     Monotonic clock: why should you use a monotonic clock (CLOCK_MONOTONIC) for duration
     measurements within a pod, but wall clock (CLOCK_REALTIME via NTP) for the window key?
     What is the risk of using CLOCK_MONOTONIC for the Redis key timestamp? -->

## Degradation

<!-- When Redis is unreachable:
     Fail-open: allow all requests (no rate limiting). Risk: DoS attacks pass through.
     Fail-closed: deny all requests. Risk: legitimate traffic is blocked; availability drops.
     Local fallback: each pod uses its own in-memory counter as a fallback.
       Per-pod limit = global_limit / pod_count. At 1000 req/s limit and 50 pods: 20 req/s per pod.
       Risk: if only 1 pod is active, the effective global limit is 20, not 1000.
     Shadow mode: rate-limit checks run against Redis but results are not enforced;
       used for tuning limits before full enforcement.
     Your answer: which policy do you choose for this API (fail-open or fallback)?
       Justify with reference to the business impact of over-permissiveness vs downtime.
     SLA math: Redis at 99.9% = 8.7h downtime/year. During those 8.7h, what happens?
     Circuit breaker: at what Redis latency p99 do you stop calling Redis and switch
     to the local fallback? (5ms is a common threshold for 1ms p99 overhead budget.) -->
MDEOF
fi

echo
echo "Work directory : $WORK"
echo
echo "Task           : fill every section of design.md so verify.sh passes."
echo
echo "  Required sections (level-2 headings):"
echo "    ## Requirements"
echo "    ## Algorithm Choice  (must mention: sliding)"
echo "    ## Distribution      (must mention: redis or lua)"
echo "    ## Clock Skew        (must mention: clock, ntp, drift, or skew)"
echo "    ## Degradation       (must mention: fallback, fail-open, fail-closed, or local)"
echo
echo "Verify + flag  : bash courses/course-14-system-design/challenges/14-design-a-distributed-rate-limiter/verify.sh"
