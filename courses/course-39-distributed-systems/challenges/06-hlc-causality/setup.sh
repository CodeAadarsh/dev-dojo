#!/usr/bin/env bash
# setup.sh — plants the HLC challenge
set -euo pipefail

WORK="$HOME/.kube-dojo-work/course-39/06-hlc-causality"
mkdir -p "$WORK/tests"

if [ ! -f "$WORK/hlc.py" ]; then
cat > "$WORK/hlc.py" << 'PYEOF'
# hlc.py — Hybrid Logical Clock
from typing import Callable, Tuple


class HLC:
    """
    Hybrid Logical Clock.

    Args:
        pt_fn: callable returning the current physical time as an int (ms or any unit).
               Injected for testability — do NOT call time.time() directly.
               Default: returns 0 (must be overridden in tests).
    """

    def __init__(self, pt_fn: Callable[[], int] = lambda: 0):
        self.pt_fn = pt_fn
        # l: maximum physical time observed
        # c: logical counter (tie-breaker when l doesn't advance)
        raise NotImplementedError("initialise self.l and self.c")

    def send(self) -> Tuple[int, int]:
        """
        Record a send or local event. Returns (l, c) to attach to the message.

        Algorithm:
          l_new = max(self.l, self.pt_fn())
          if l_new == self.l: c += 1
          else: c = 0
          l = l_new
          return (l, c)
        """
        raise NotImplementedError

    def recv(self, l_msg: int, c_msg: int) -> Tuple[int, int]:
        """
        Record receipt of a message with timestamp (l_msg, c_msg). Returns (l, c).

        Algorithm:
          l_new = max(self.l, l_msg, self.pt_fn())
          if l_new == self.l == l_msg: c = max(self.c, c_msg) + 1
          elif l_new == self.l:        c = self.c + 1
          elif l_new == l_msg:         c = c_msg + 1
          else:                        c = 0
          l = l_new
          return (l, c)
        """
        raise NotImplementedError

    def now(self) -> Tuple[int, int]:
        """Return the current (l, c) without advancing the clock."""
        raise NotImplementedError

    @staticmethod
    def compare(a: Tuple[int, int], b: Tuple[int, int]) -> int:
        """
        Compare two HLC timestamps.
        Returns: -1 if a < b, 0 if a == b, 1 if a > b
        Comparison is lexicographic: (l, c).
        """
        raise NotImplementedError
PYEOF
fi

cat > "$WORK/tests/__init__.py" << 'PYEOF'
PYEOF

cat > "$WORK/tests/test_hlc.py" << 'PYEOF'
import sys, os
sys.path.insert(0, os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
import pytest
from hlc import HLC


class TestBasic:
    def test_initial_state(self):
        hlc = HLC(pt_fn=lambda: 100)
        l, c = hlc.now()
        assert l == 0 and c == 0

    def test_send_advances(self):
        t = [0]
        def pt(): t[0] += 10; return t[0]
        hlc = HLC(pt_fn=pt)
        ts1 = hlc.send()
        ts2 = hlc.send()
        assert HLC.compare(ts2, ts1) > 0

    def test_send_uses_physical_time(self):
        hlc = HLC(pt_fn=lambda: 1000)
        l, c = hlc.send()
        assert l == 1000
        assert c == 0

    def test_send_increments_c_when_l_unchanged(self):
        hlc = HLC(pt_fn=lambda: 500)
        l1, c1 = hlc.send()  # l=500, c=0
        l2, c2 = hlc.send()  # pt=500 again, l unchanged, c++
        assert l2 == 500
        assert c2 == c1 + 1


class TestCausality:
    def test_recv_preserves_causality(self):
        # Node A is 500ms ahead
        hlc_a = HLC(pt_fn=lambda: 1500)
        hlc_b = HLC(pt_fn=lambda: 1000)  # 500ms behind

        ts_a = hlc_a.send()  # from A's perspective
        ts_b = hlc_b.recv(*ts_a)  # B receives A's message
        # B's clock must be AFTER A's send timestamp
        assert HLC.compare(ts_b, ts_a) > 0

    def test_recv_advances_beyond_physical(self):
        # B receives a message from a node with far-ahead clock
        hlc_b = HLC(pt_fn=lambda: 1000)
        ts_b = hlc_b.recv(2000, 5)  # message from node at t=2000
        l, c = ts_b
        assert l >= 2000, "l must advance to at least msg timestamp"

    def test_causality_chain(self):
        times = {"a": 100, "b": 100, "c": 100}
        hlc_a = HLC(pt_fn=lambda: times["a"])
        hlc_b = HLC(pt_fn=lambda: times["b"])
        hlc_c = HLC(pt_fn=lambda: times["c"])

        ts_a = hlc_a.send()          # a sends to b
        times["b"] = 110
        ts_b = hlc_b.recv(*ts_a)     # b receives
        times["b"] = 115
        ts_b2 = hlc_b.send()         # b sends to c
        times["c"] = 90              # c has SLOW clock
        ts_c = hlc_c.recv(*ts_b2)    # c receives

        # Causality: a → b → c
        assert HLC.compare(ts_c, ts_a) > 0
        assert HLC.compare(ts_c, ts_b) > 0
        assert HLC.compare(ts_b, ts_a) > 0


class TestComparison:
    def test_equal(self):
        assert HLC.compare((100, 3), (100, 3)) == 0

    def test_l_dominates(self):
        assert HLC.compare((200, 0), (100, 999)) > 0

    def test_c_tiebreaks(self):
        assert HLC.compare((100, 5), (100, 3)) > 0

    def test_less_than(self):
        assert HLC.compare((50, 0), (100, 0)) < 0
PYEOF

echo
echo "Work directory : $WORK"
echo "Task           : implement HLC in hlc.py"
echo
echo "Quick start    : cd $WORK && python3 -m venv .venv && . .venv/bin/activate && pip install pytest"
echo "Run tests      : .venv/bin/pytest tests/ -v"
echo "Verify + flag  : bash courses/course-39-distributed-systems/challenges/06-hlc-causality/verify.sh"
