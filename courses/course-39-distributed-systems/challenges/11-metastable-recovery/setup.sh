#!/usr/bin/env bash
# setup.sh — plants the metastable-recovery challenge
set -euo pipefail

WORK="$HOME/.kube-dojo-work/course-39/11-metastable-recovery"
mkdir -p "$WORK/tests"

# ── metastable_sim.py ───────────────────────────────────────────────────────
cat > "$WORK/metastable_sim.py" << 'PYEOF'
"""
Discrete-time simulation of a service under metastable thundering-herd failure.

Time advances in 1-second ticks. Each tick:
  1. New organic requests arrive (Poisson around ORGANIC_ARRIVAL).
  2. Pending retries whose fire_at <= t are added to the arrival pool.
  3. The rate limiter decides which requests to accept (up to its current limit).
  4. The service processes accepted requests; success/fail depends on load.
  5. Failed requests are queued for retry using the backoff policy.
  6. Statistics are recorded.

The simulation starts in a metastable state (t=0):
  - arrival_rate already 2× normal due to accumulated retries
  - inflight count already 3×
  - error rate already 65%

Your job: implement AdaptiveRateLimiter and ExponentialBackoff in resilience.py
so that SimResult.throughput_at(30) >= 0.70.
"""
from __future__ import annotations
import random
import math
from dataclasses import dataclass, field
from typing import List, Optional


ORGANIC_ARRIVAL = 1000       # req/s the service was designed for
SERVICE_CAPACITY = 1000      # max req/s the service can handle at <5% error
INFLIGHT_CAP = 500           # above this, error rate climbs steeply
NORMAL_ERROR_RATE = 0.02     # baseline error probability
SIMULATION_TICKS = 30        # seconds of simulated time


def _error_rate_at_load(accepted: int) -> float:
    """Model: error rate climbs non-linearly above capacity."""
    if accepted <= SERVICE_CAPACITY * 0.5:
        return NORMAL_ERROR_RATE
    if accepted <= SERVICE_CAPACITY:
        excess = (accepted - SERVICE_CAPACITY * 0.5) / (SERVICE_CAPACITY * 0.5)
        return NORMAL_ERROR_RATE + 0.08 * excess
    excess = (accepted - SERVICE_CAPACITY) / SERVICE_CAPACITY
    return min(0.95, 0.10 + 0.80 * (1 - math.exp(-2 * excess)))


@dataclass
class TickStat:
    tick: int
    arrived: int
    accepted: int
    succeeded: int
    rejected_429: int
    error_rate: float
    pending_retries: int


@dataclass
class SimResult:
    ticks: List[TickStat] = field(default_factory=list)

    def throughput_at(self, t: int) -> float:
        """Fraction of ORGANIC_ARRIVAL that succeeded at tick t (1.0 = fully recovered)."""
        s = next((s for s in self.ticks if s.tick == t), None)
        if s is None:
            return 0.0
        return s.succeeded / ORGANIC_ARRIVAL

    def max_throughput(self) -> float:
        return max(s.succeeded / ORGANIC_ARRIVAL for s in self.ticks)

    def recovery_tick(self, threshold: float = 0.70) -> Optional[int]:
        """First tick where throughput >= threshold, or None if never."""
        for s in self.ticks:
            if s.succeeded / ORGANIC_ARRIVAL >= threshold:
                return s.tick
        return None


@dataclass
class _RetryRequest:
    fire_at: float   # simulated second when retry should be attempted
    attempt: int


def run_simulation(
    rate_limiter=None,
    backoff=None,
    seed: int = 42,
) -> SimResult:
    """
    Run the metastable recovery simulation.

    Parameters
    ----------
    rate_limiter : AdaptiveRateLimiter | None
        If None, every request is accepted (no load shedding).
    backoff : ExponentialBackoff | None
        If None, retries happen immediately (delay=0, thundering herd).
    seed : int
        RNG seed for reproducibility.

    Returns
    -------
    SimResult with per-tick statistics.
    """
    rng = random.Random(seed)
    result = SimResult()

    # Start in metastable state: large retry backlog
    pending: List[_RetryRequest] = []
    for _ in range(2000):
        pending.append(_RetryRequest(fire_at=rng.uniform(0, 2), attempt=1))

    for t in range(1, SIMULATION_TICKS + 1):
        # 1. Organic arrivals (Poisson)
        organic = rng.randint(
            int(ORGANIC_ARRIVAL * 0.9), int(ORGANIC_ARRIVAL * 1.1)
        )

        # 2. Retries that fire this tick
        firing = [r for r in pending if r.fire_at <= t]
        pending = [r for r in pending if r.fire_at > t]
        retries_firing = len(firing)

        total_arrived = organic + retries_firing

        # 3. Rate limiting
        accepted = 0
        rejected = 0
        accepted_requests = []

        # Estimate current inflight from last tick's load (simplified)
        current_load_estimate = total_arrived

        for i in range(total_arrived):
            # Determine attempt number (organic = attempt 0)
            attempt = 0 if i < organic else firing[i - organic].attempt
            if rate_limiter is not None:
                # Use error_rate from previous tick for adaptation
                prev_err = result.ticks[-1].error_rate if result.ticks else 0.65
                inflight_est = max(0, current_load_estimate - accepted)
                if rate_limiter.should_accept(inflight=inflight_est, error_rate=prev_err):
                    accepted += 1
                    accepted_requests.append(attempt)
                else:
                    rejected += 1
                    # Rejected requests (429) also retry
                    if backoff is not None:
                        delay = backoff.next_delay(attempt + 1)
                    else:
                        delay = 0.1
                    pending.append(_RetryRequest(
                        fire_at=t + delay,
                        attempt=attempt + 1
                    ))
            else:
                accepted += 1
                accepted_requests.append(attempt)

        # 4. Service processes accepted requests
        err_rate = _error_rate_at_load(accepted)
        succeeded = 0
        failed_indices = []
        for idx, attempt in enumerate(accepted_requests):
            if rng.random() > err_rate:
                succeeded += 1
            else:
                failed_indices.append((idx, attempt))

        # 5. Failed requests retry
        for _, attempt in failed_indices:
            if backoff is not None:
                delay = backoff.next_delay(attempt + 1)
            else:
                delay = 0.1
            pending.append(_RetryRequest(
                fire_at=t + delay,
                attempt=attempt + 1,
            ))

        # 6. Update rate limiter
        if rate_limiter is not None:
            rate_limiter.update(
                success_count=succeeded,
                error_count=len(failed_indices),
            )

        result.ticks.append(TickStat(
            tick=t,
            arrived=total_arrived,
            accepted=accepted,
            succeeded=succeeded,
            rejected_429=rejected,
            error_rate=err_rate,
            pending_retries=len(pending),
        ))

    return result
PYEOF

# ── resilience.py (stub) ────────────────────────────────────────────────────
cat > "$WORK/resilience.py" << 'PYEOF'
"""
Implement the two resilience primitives that break the metastable feedback loop.

Both classes are used by metastable_sim.run_simulation(). Read metastable_sim.py
to understand the full contract.
"""
from __future__ import annotations
import random
import math


class AdaptiveRateLimiter:
    """
    Token-bucket / inflight-count based rate limiter that adapts its limit
    based on observed error rate.

    Adaptation rules (implement these):
      - If the last error rate > 0.20: decrease limit by ~10% (but not below min_limit)
      - If the last error rate < 0.05: increase limit by ~5% (but not above max_limit)
      - Otherwise: hold steady

    should_accept() is called once per arriving request per tick.
    update() is called once per tick with the tick's success/error counts.
    """

    def __init__(
        self,
        initial_limit: int = 600,
        min_limit: int = 100,
        max_limit: int = 1500,
    ) -> None:
        raise NotImplementedError

    def should_accept(self, inflight: int, error_rate: float) -> bool:
        """
        Return True if this request should be accepted.
        Return False to shed load (reject with 429).

        inflight  — approximate count of requests currently in-flight this tick
        error_rate — error rate from the PREVIOUS tick (use for decisions)
        """
        raise NotImplementedError

    def update(self, success_count: int, error_count: int) -> None:
        """
        Called once per tick after all requests are processed.
        Use this to adjust the internal limit based on observed health.
        """
        raise NotImplementedError


class ExponentialBackoff:
    """
    Computes per-attempt retry delays with optional full jitter.

    Formula (full jitter — preferred):
        cap = min(max_delay, base_delay * 2 ** attempt)
        delay = random.uniform(0, cap)

    Formula (decorrelated jitter — also acceptable):
        delay = min(max_delay, random.uniform(base_delay, prev_delay * 3))

    The key property: delays must NOT be deterministic. If 1000 clients all
    get the same delay, they all retry at the same second → thundering herd.
    Adding randomness spreads them across a window.
    """

    def __init__(
        self,
        base_delay: float = 1.0,
        max_delay: float = 30.0,
        jitter: bool = True,
    ) -> None:
        raise NotImplementedError

    def next_delay(self, attempt: int) -> float:
        """
        Return delay in simulated seconds before the next retry attempt.

        attempt — 1-based attempt number (1 = first retry after initial failure)

        Must return a positive float. With jitter=True, different calls with
        the same attempt must return different values.
        """
        raise NotImplementedError
PYEOF

# ── tests/test_resilience.py (visible tests) ────────────────────────────────
cat > "$WORK/tests/test_resilience.py" << 'PYEOF'
"""Visible tests for metastable recovery challenge."""
import statistics
import pytest
from resilience import AdaptiveRateLimiter, ExponentialBackoff
from metastable_sim import run_simulation


class TestExponentialBackoff:
    def test_instantiation(self):
        b = ExponentialBackoff()
        assert b is not None

    def test_returns_positive_delay(self):
        b = ExponentialBackoff()
        for attempt in range(1, 6):
            delay = b.next_delay(attempt)
            assert delay > 0, f"delay must be positive for attempt {attempt}"

    def test_does_not_exceed_max_delay(self):
        b = ExponentialBackoff(base_delay=1.0, max_delay=10.0)
        for attempt in range(1, 20):
            assert b.next_delay(attempt) <= 10.1  # small floating point tolerance

    def test_jitter_produces_variance(self):
        """With jitter=True, same attempt must not always produce same delay."""
        b = ExponentialBackoff(jitter=True)
        delays = [b.next_delay(3) for _ in range(100)]
        stdev = statistics.stdev(delays)
        mean = statistics.mean(delays)
        assert stdev > mean * 0.1, (
            f"Jitter stdev={stdev:.3f} should be > 10% of mean={mean:.3f}. "
            "Without jitter, all clients retry simultaneously (thundering herd)."
        )

    def test_no_jitter_is_deterministic(self):
        """With jitter=False, same attempt should always produce same delay."""
        b = ExponentialBackoff(jitter=False)
        delays = [b.next_delay(3) for _ in range(20)]
        assert len(set(delays)) == 1, "Without jitter, delay should be deterministic"


class TestAdaptiveRateLimiter:
    def test_instantiation(self):
        rl = AdaptiveRateLimiter()
        assert rl is not None

    def test_accepts_below_limit(self):
        rl = AdaptiveRateLimiter(initial_limit=500)
        # First few requests should be accepted
        accepted = sum(
            1 for _ in range(100)
            if rl.should_accept(inflight=0, error_rate=0.02)
        )
        assert accepted > 50, "Should accept requests when well below limit"

    def test_sheds_load_when_over_limit(self):
        rl = AdaptiveRateLimiter(initial_limit=100)
        # When inflight >> limit, should start rejecting
        results = [
            rl.should_accept(inflight=200, error_rate=0.80)
            for _ in range(100)
        ]
        rejected = results.count(False)
        assert rejected >= 50, (
            "Should shed at least 50% of load when inflight (200) >> limit (100) "
            "and error_rate is 80%"
        )

    def test_limit_decreases_under_high_error_rate(self):
        rl = AdaptiveRateLimiter(initial_limit=500)
        limit_before = rl.initial_limit if hasattr(rl, 'initial_limit') else 500
        # Simulate 5 ticks of high error rate
        for _ in range(5):
            rl.update(success_count=50, error_count=450)
        # Now should accept fewer requests (we can't read limit directly,
        # but behaviour should be more conservative)
        accepted_after = sum(
            1 for _ in range(1000)
            if rl.should_accept(inflight=0, error_rate=0.90)
        )
        assert accepted_after < 1000, "After high error updates, should reject some requests"

    def test_limit_increases_during_recovery(self):
        rl = AdaptiveRateLimiter(initial_limit=200, min_limit=100, max_limit=1500)
        # Simulate 10 ticks of healthy operation
        for _ in range(10):
            rl.update(success_count=190, error_count=10)  # ~5% error
        # Should now accept more (limit should have grown)
        accepted = sum(
            1 for _ in range(1000)
            if rl.should_accept(inflight=0, error_rate=0.02)
        )
        assert accepted > 500, "After recovery ticks, rate limiter should relax"


class TestSimulationRecovery:
    def test_no_mitigation_stays_metastable(self):
        """Without any mitigation the system stays broken at t=30."""
        result = run_simulation(rate_limiter=None, backoff=None)
        throughput = result.throughput_at(30)
        assert throughput < 0.30, (
            f"Without mitigation, throughput at t=30 should be < 30%, got {throughput:.2%}. "
            "The simulation is not starting in the metastable state correctly."
        )

    def test_both_mechanisms_recover(self):
        """With both mechanisms together, system should recover to >= 70%."""
        rl = AdaptiveRateLimiter()
        backoff = ExponentialBackoff(jitter=True)
        result = run_simulation(rate_limiter=rl, backoff=backoff)
        throughput = result.throughput_at(30)
        assert throughput >= 0.70, (
            f"With AdaptiveRateLimiter + ExponentialBackoff(jitter=True), "
            f"throughput at t=30 should be >= 70%, got {throughput:.2%}. "
            "Check your adaptation rules and jitter implementation."
        )
PYEOF

echo
echo "Work directory: $WORK"
echo
echo "Implement resilience.py, then:"
echo "  cd $WORK"
echo "  python3 -m venv .venv && . .venv/bin/activate && pip install pytest"
echo "  python3 -m pytest tests/ -v"
PYEOF
