#!/usr/bin/env bash
# verify.sh — verifier for challenge 06-hlc-causality
set -uo pipefail

WORK="$HOME/.kube-dojo-work/course-39/06-hlc-causality"
FLAG='KUBE{hlc_always_advances_hybrid_time}'

fail() { echo "FAIL: $1"; exit 1; }

[ -d "$WORK" ] || fail "work directory missing — run setup.sh first"
[ -f "$WORK/hlc.py" ] || fail "hlc.py not found"

cd "$WORK"

if [ -f ".venv/bin/pytest" ]; then
    PYTEST=".venv/bin/pytest"
elif command -v pytest >/dev/null 2>&1; then
    PYTEST="pytest"
else
    fail "pytest not found — pip install pytest"
fi

HIDDEN_DIR="$WORK/.hidden_tests"
mkdir -p "$HIDDEN_DIR"

cat > "$HIDDEN_DIR/__init__.py" << 'PYEOF'
PYEOF

cat > "$HIDDEN_DIR/test_hidden_hlc.py" << 'PYEOF'
import sys, os
sys.path.insert(0, os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
from hlc import HLC


def test_counter_does_not_grow_unboundedly_on_drift():
    """When a 500ms-ahead message arrives, l advances but c resets to c_msg+1, not accumulates."""
    hlc = HLC(pt_fn=lambda: 1000)
    # Receive 50 messages from a 500ms-ahead sender
    l_msg, c_msg = 1500, 0
    for _ in range(50):
        c_msg += 1
        ts = hlc.recv(l_msg, c_msg)
    l, c = ts
    # c should be c_msg + 1 = 51, NOT 50 accumulated increments from local
    assert l == 1500
    assert c <= 55, f"counter should not accumulate unboundedly, got c={c}"


def test_send_after_recv_is_always_greater():
    tick = [0]
    def pt():
        tick[0] += 1
        return tick[0]
    hlc = HLC(pt_fn=pt)
    recv_ts = hlc.recv(100, 5)  # receives from future
    send_ts = hlc.send()
    assert HLC.compare(send_ts, recv_ts) > 0, \
        "send() after recv() must produce a timestamp > recv result"


def test_monotonic_across_many_events():
    t = [0]
    def pt():
        import random
        t[0] += random.randint(0, 2)
        return t[0]
    hlc = HLC(pt_fn=pt)
    timestamps = [hlc.send() for _ in range(1000)]
    for i in range(1, len(timestamps)):
        assert HLC.compare(timestamps[i], timestamps[i-1]) > 0, \
            f"HLC not monotonic at step {i}"


def test_now_does_not_advance():
    hlc = HLC(pt_fn=lambda: 500)
    ts1 = hlc.send()
    ts2 = hlc.now()
    ts3 = hlc.now()
    assert ts2 == ts3 == ts1, "now() must not change the clock"
PYEOF

if $PYTEST tests/ "$HIDDEN_DIR/" -q 2>&1; then
    echo
    echo "HLC implementation verified. Flag:"
    echo
    echo "    $FLAG"
else
    fail "tests failed — fix hlc.py and retry"
fi
