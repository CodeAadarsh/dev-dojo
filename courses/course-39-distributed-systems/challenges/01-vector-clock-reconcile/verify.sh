#!/usr/bin/env bash
# verify.sh — verifier for challenge 01-vector-clock-reconcile
set -uo pipefail

WORK="$HOME/.kube-dojo-work/course-39/01-vector-clock-reconcile"
FLAG='KUBE{vector_clock_wins_concurrent_merge}'

fail() { echo "FAIL: $1"; exit 1; }

[ -d "$WORK" ] || fail "work directory missing — run setup.sh first"
[ -f "$WORK/vector_clock.py" ] || fail "vector_clock.py not found — run setup.sh first"

cd "$WORK"

if [ -f ".venv/bin/pytest" ]; then
    PYTEST=".venv/bin/pytest"
elif command -v pytest >/dev/null 2>&1; then
    PYTEST="pytest"
else
    fail "pytest not found — activate venv: python3 -m venv .venv && . .venv/bin/activate && pip install pytest"
fi

HIDDEN_DIR="$WORK/.hidden_tests"
mkdir -p "$HIDDEN_DIR"

cat > "$HIDDEN_DIR/__init__.py" << 'PYEOF'
PYEOF

cat > "$HIDDEN_DIR/test_hidden_vc.py" << 'PYEOF'
"""Hidden verifier tests — edge cases for vector clock correctness."""
import sys, os
sys.path.insert(0, os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
from vector_clock import VectorClock


def mk(nid, n, vals):
    vc = VectorClock(nid, n)
    vc.clock = list(vals)
    return vc


def test_copy_is_independent():
    vc = VectorClock("A", 3)
    vc.clock = [1, 2, 3]
    c = vc.copy()
    c.clock[0] = 999
    assert vc.clock[0] == 1, "copy() must return an independent object"


def test_receive_does_not_mutate_msg():
    vc = VectorClock("B", 3)
    msg = [5, 3, 2]
    original = list(msg)
    vc.receive_event(msg)
    assert msg == original, "receive_event must not mutate the message clock"


def test_concurrent_then_merge_idempotent():
    vc = VectorClock("A", 2)
    r1 = vc.merge_values(["x", "y"], [2, 0], ["y", "z"], [0, 2])
    r2 = vc.merge_values(["y", "z"], [0, 2], ["x", "y"], [2, 0])
    assert sorted(r1) == sorted(r2), "merge must be commutative"


def test_before_is_not_concurrent():
    a = mk("A", 3, [1, 1, 1])
    b = mk("B", 3, [2, 2, 2])
    assert a.compare(b) == "before"
    assert b.compare(a) == "after"


def test_receive_event_idempotent_slot_increment():
    """Receiving same message twice must only increment own slot twice, not corrupt merge."""
    vc = VectorClock("C", 3)
    msg = [3, 2, 0]
    vc.receive_event(msg)
    state_after_first = list(vc.clock)
    vc.receive_event(msg)
    # second receive: max([3,2,1],[3,2,0])=[3,2,1], C++ → [3,2,2]
    assert vc.clock[2] == state_after_first[2] + 1
    assert vc.clock[0] == 3
    assert vc.clock[1] == 2


def test_five_node_concurrent():
    a = mk("A", 5, [5, 0, 0, 0, 0])
    b = mk("B", 5, [0, 5, 0, 0, 0])
    assert a.compare(b) == "concurrent"
    assert b.compare(a) == "concurrent"
PYEOF

if $PYTEST tests/ "$HIDDEN_DIR/" -q 2>&1; then
    echo
    echo "All vector clock tests passed. Flag:"
    echo
    echo "    $FLAG"
else
    fail "some tests failed — fix vector_clock.py and retry"
fi
