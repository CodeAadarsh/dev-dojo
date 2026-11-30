#!/usr/bin/env bash
# Verifier for "Metastable Recovery: Load Shedding Under Thundering Herd"
set -uo pipefail

WORK="$HOME/.kube-dojo-work/course-39/11-metastable-recovery"
FLAG='KUBE{jitter_breaks_thundering_herd_metastable}'

fail() { echo "FAIL: $1"; exit 1; }

[ -d "$WORK" ] || fail "work directory missing — run setup.sh first"
[ -f "$WORK/resilience.py" ] || fail "resilience.py not found in $WORK"

cd "$WORK"

if [ -f ".venv/bin/pytest" ]; then
    PYTEST=".venv/bin/pytest"
elif command -v pytest >/dev/null 2>&1; then
    PYTEST="pytest"
else
    fail "pytest not found — run: python3 -m venv .venv && . .venv/bin/activate && pip install pytest"
fi

HIDDEN_DIR="$WORK/.hidden_tests"
mkdir -p "$HIDDEN_DIR"

cat > "$HIDDEN_DIR/__init__.py" << 'PYEOF'
PYEOF

cat > "$HIDDEN_DIR/test_hidden_metastable.py" << 'PYEOF'
"""
Hidden verifier tests for the metastable recovery challenge.
These tests are written to disk by verify.sh at run time.
"""
import statistics
import pytest
import sys
import os

sys.path.insert(0, os.path.dirname(os.path.dirname(os.path.abspath(__file__))))

from resilience import AdaptiveRateLimiter, ExponentialBackoff
from metastable_sim import run_simulation, ORGANIC_ARRIVAL


class TestJitterIsReal:
    """The jitter must be statistically meaningful — not just ±0.001."""

    def test_jitter_stddev_at_least_20pct_of_mean(self):
        b = ExponentialBackoff(jitter=True)
        delays = [b.next_delay(3) for _ in range(500)]
        mean = statistics.mean(delays)
        stdev = statistics.stdev(delays)
        assert stdev > mean * 0.20, (
            f"Jitter stddev={stdev:.3f} must be > 20% of mean={mean:.3f}. "
            "Insufficient jitter allows thundering herd retry storms."
        )

    def test_jitter_delays_vary_on_same_attempt(self):
        b = ExponentialBackoff(jitter=True)
        d = [b.next_delay(2) for _ in range(50)]
        assert len(set(d)) >= 10, (
            "With jitter=True, 50 calls to next_delay(2) must produce at "
            "least 10 distinct values — otherwise clients all retry together."
        )

    def test_no_jitter_is_deterministic(self):
        b = ExponentialBackoff(jitter=False)
        delays = {b.next_delay(3) for _ in range(30)}
        assert len(delays) == 1, "jitter=False must be fully deterministic"

    def test_delays_increase_with_attempt(self):
        b = ExponentialBackoff(jitter=False, base_delay=1.0, max_delay=60.0)
        prev = 0.0
        for attempt in range(1, 7):
            d = b.next_delay(attempt)
            assert d >= prev, (
                f"attempt {attempt}: delay {d} must be >= previous {prev}"
            )
            prev = d


class TestAdaptiveRateLimiterBehavior:
    """The rate limiter must actually adapt — not just be a fixed threshold."""

    def test_limit_decreases_under_sustained_errors(self):
        rl = AdaptiveRateLimiter(initial_limit=800, min_limit=100, max_limit=1500)
        # 10 ticks of 90% error rate
        for _ in range(10):
            rl.update(success_count=10, error_count=90)
        # At inflight=0, should accept fewer than 800 to prove limit dropped
        accepted = sum(
            1 for _ in range(800)
            if rl.should_accept(inflight=0, error_rate=0.90)
        )
        assert accepted < 700, (
            f"After 10 high-error ticks, limit should have decreased from 800. "
            f"Accepted {accepted}/800 requests — still at or above initial limit."
        )

    def test_limit_does_not_drop_below_min(self):
        rl = AdaptiveRateLimiter(initial_limit=200, min_limit=100, max_limit=1500)
        # 100 ticks of 100% error — limit should not go below min_limit
        for _ in range(100):
            rl.update(success_count=0, error_count=100)
        # At inflight=0, should still accept at least min_limit per tick
        accepted = sum(
            1 for _ in range(2000)
            if rl.should_accept(inflight=0, error_rate=0.99)
        )
        assert accepted >= 50, (
            f"Rate limiter must not drop below min_limit=100 even under 100% errors. "
            f"Accepted only {accepted}/2000 — may have dropped to 0."
        )

    def test_limit_grows_during_healthy_ticks(self):
        rl = AdaptiveRateLimiter(initial_limit=200, min_limit=100, max_limit=1500)
        # 15 ticks of healthy operation
        for _ in range(15):
            rl.update(success_count=190, error_count=10)  # ~5% error
        accepted = sum(
            1 for _ in range(2000)
            if rl.should_accept(inflight=0, error_rate=0.02)
        )
        assert accepted > 250, (
            f"After 15 healthy ticks starting at limit=200, limit should have grown. "
            f"Accepted {accepted}/2000 — limit may not be increasing."
        )

    def test_does_not_exceed_max_limit(self):
        rl = AdaptiveRateLimiter(initial_limit=1400, min_limit=100, max_limit=1500)
        for _ in range(50):
            rl.update(success_count=1000, error_count=0)
        accepted = sum(
            1 for _ in range(3000)
            if rl.should_accept(inflight=0, error_rate=0.00)
        )
        assert accepted <= 1600, (
            f"Rate limiter must not exceed max_limit=1500. "
            f"Accepted {accepted}/3000 — may have grown unboundedly."
        )


class TestSimulationWithMechanisms:
    """End-to-end simulation tests with and without mitigations."""

    def test_rate_limiter_alone_improves_throughput(self):
        """Rate limiter alone should provide some improvement over baseline."""
        result_base = run_simulation(rate_limiter=None, backoff=None, seed=42)
        rl = AdaptiveRateLimiter()
        result_rl = run_simulation(rate_limiter=rl, backoff=None, seed=42)
        t_base = result_base.throughput_at(30)
        t_rl = result_rl.throughput_at(30)
        assert t_rl > t_base + 0.05, (
            f"Rate limiter alone should improve throughput vs baseline. "
            f"Baseline: {t_base:.2%}, with RL only: {t_rl:.2%}"
        )

    def test_backoff_alone_improves_throughput(self):
        """Backoff alone (smoothing retries) should improve throughput vs zero-jitter."""
        b = ExponentialBackoff(jitter=True)
        result = run_simulation(rate_limiter=None, backoff=b, seed=42)
        t = result.throughput_at(30)
        result_no_backoff = run_simulation(rate_limiter=None, backoff=None, seed=42)
        t_no = result_no_backoff.throughput_at(30)
        assert t > t_no + 0.05, (
            f"Backoff alone should improve throughput vs immediate retry. "
            f"No backoff: {t_no:.2%}, with backoff: {t:.2%}"
        )

    def test_combined_recovery_at_t20(self):
        """System should show recovery trend well before t=30."""
        rl = AdaptiveRateLimiter()
        b = ExponentialBackoff(jitter=True)
        result = run_simulation(rate_limiter=rl, backoff=b, seed=42)
        t20 = result.throughput_at(20)
        assert t20 >= 0.40, (
            f"By t=20, throughput should be >= 40% (recovering trend). Got {t20:.2%}."
        )

    def test_combined_recovery_at_t30(self):
        """Final check: 70% recovery by t=30 with both mechanisms."""
        rl = AdaptiveRateLimiter()
        b = ExponentialBackoff(jitter=True)
        result = run_simulation(rate_limiter=rl, backoff=b, seed=42)
        t30 = result.throughput_at(30)
        assert t30 >= 0.70, (
            f"With AdaptiveRateLimiter + ExponentialBackoff(jitter=True), "
            f"throughput at t=30 must be >= 70%. Got {t30:.2%}. "
            "Tune your adaptation rates or jitter range."
        )

    def test_different_seeds_still_recover(self):
        """Recovery should work across different random seeds (not just seed=42)."""
        passed = 0
        for seed in [1, 7, 13, 99, 2026]:
            rl = AdaptiveRateLimiter()
            b = ExponentialBackoff(jitter=True)
            result = run_simulation(rate_limiter=rl, backoff=b, seed=seed)
            if result.throughput_at(30) >= 0.60:
                passed += 1
        assert passed >= 4, (
            f"Recovery must be robust: passed {passed}/5 seeds at >= 60% throughput. "
            "Implementation may be over-tuned to seed=42."
        )
PYEOF

if $PYTEST tests/ "$HIDDEN_DIR/" -q 2>&1; then
    echo
    echo "All tests passed. Submit this flag in the platform:"
    echo
    echo "    $FLAG"
else
    fail "test suite has failures — fix your implementation and retry"
fi
