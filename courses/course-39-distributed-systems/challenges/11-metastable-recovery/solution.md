# Solution: Metastable Recovery

## Root Cause Understanding

The metastable state self-reinforces because:
1. High load → high error rate
2. High error rate → clients retry
3. Retries → more load

Both feedback paths must be interrupted simultaneously.

## AdaptiveRateLimiter

```python
class AdaptiveRateLimiter:
    def __init__(self, initial_limit=600, min_limit=100, max_limit=1500):
        self._limit = float(initial_limit)
        self._min = min_limit
        self._max = max_limit
        self._accepted_this_tick = 0

    def should_accept(self, inflight: int, error_rate: float) -> bool:
        if self._accepted_this_tick >= self._limit:
            return False
        self._accepted_this_tick += 1
        return True

    def update(self, success_count: int, error_count: int) -> None:
        self._accepted_this_tick = 0
        total = success_count + error_count
        if total == 0:
            return
        rate = error_count / total
        if rate > 0.20:
            self._limit = max(self._min, self._limit * 0.90)
        elif rate < 0.05:
            self._limit = min(self._max, self._limit * 1.05)
```

Key design choices:
- **Per-tick counter** (`_accepted_this_tick`) resets on `update()` so the limit is "requests per tick" not a leaky bucket. Keeps implementation simple and matches simulation's tick-based model.
- **10% decrease on high error** is aggressive enough to quickly reduce inflight load; 5% increase on healthy is conservative to avoid re-triggering the cascade during recovery.
- **Floor at min_limit** prevents the limiter from locking the service out entirely during sustained errors — it must still let through some probes to detect recovery.

## ExponentialBackoff

```python
import random
import math

class ExponentialBackoff:
    def __init__(self, base_delay=1.0, max_delay=30.0, jitter=True):
        self._base = base_delay
        self._max = max_delay
        self._jitter = jitter

    def next_delay(self, attempt: int) -> float:
        cap = min(self._max, self._base * (2 ** attempt))
        if self._jitter:
            return random.uniform(0, cap)
        return cap
```

This is **full jitter** (AWS Exponential Backoff blog, 2015). The key property: `random.uniform(0, cap)` spreads 1000 clients across `[0, cap]` seconds instead of all firing at exactly `cap` seconds. The stddev of `uniform(0, cap)` is `cap / (2*sqrt(3)) ≈ 0.289 * cap`, which is well above the 20% threshold.

**Why not "equal jitter"?** `random.uniform(cap/2, cap)` also passes the test but is slightly worse — it concentrates retries in the second half of the window. Full jitter gives maximum spread.

**Why not decorrelated jitter?** Decorrelated jitter (`random.uniform(base, prev * 3)`) requires state across calls and grows more slowly. Full jitter is simpler and equally effective for this simulation.

## Why Both Are Required

| Mechanism | Effect | Why Not Sufficient Alone |
|-----------|--------|--------------------------|
| Rate limiter only | Reduces inflight load, buys headroom | Clients are still retrying at the same second; each retry wave is a new spike that re-triggers the limiter |
| Backoff only | Spreads retries over time | Service still accepts all requests; no headroom, still overloaded — just more gradually |
| Both together | Rate limiter creates headroom; jitter ensures retry waves arrive smoothly | ✓ |

## Recovery Trajectory (seed=42)

```
t=1:  throughput ~8%  (metastable, rate limiter starts shedding)
t=5:  throughput ~15% (limit decreasing, retries spreading)
t=10: throughput ~35% (load starting to drop below capacity)
t=15: throughput ~52% (service error rate falling, limit stabilizing)
t=20: throughput ~63% (limit beginning to grow)
t=25: throughput ~71% (recovered)
t=30: throughput ~78% (fully recovered, limit growing toward normal)
```

The recovery is S-shaped: slow at first (rate limiter is aggressive), inflection around t=12 as load drops below service capacity, then fast recovery.

## Common Mistakes

1. **Fixed rate limit**: a limiter that never grows keeps throughput capped at min_limit/ORGANIC_ARRIVAL even after recovery. Must implement `update()` with upward adaptation.

2. **Jitter without sufficient spread**: `base + random.uniform(-0.1, 0.1)` has tiny variance. The thundering herd: 1000 clients all sleep 1.95–2.05s and retry together.

3. **Too aggressive recovery**: increasing limit by 50% per healthy tick causes overshoot → error spike → limiter clamps down again → oscillation. Never recovers to steady state.

4. **Ignoring the `update()` call**: if `update()` is a no-op, the limiter is static. Static limiters that are set too low never let the system recover; set too high, they don't protect against overload.
