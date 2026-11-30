#!/usr/bin/env bash
# verify.sh — verifier for challenge 08-gossip-convergence
set -uo pipefail

WORK="$HOME/.kube-dojo-work/course-39/08-gossip-convergence"
FLAG='KUBE{gossip_convergence_in_log_n_rounds}'

fail() { echo "FAIL: $1"; exit 1; }

[ -d "$WORK" ] || fail "work directory missing — run setup.sh first"
[ -f "$WORK/gossip.py" ] || fail "gossip.py not found"

cd "$WORK"

if [ -f ".venv/bin/pytest" ]; then
    PYTEST=".venv/bin/pytest"
elif command -v pytest >/dev/null 2>&1; then
    PYTEST="pytest"
else
    fail "pytest not found"
fi

HIDDEN_DIR="$WORK/.hidden_tests"
mkdir -p "$HIDDEN_DIR"

cat > "$HIDDEN_DIR/__init__.py" << 'PYEOF'
PYEOF

cat > "$HIDDEN_DIR/test_hidden_gossip.py" << 'PYEOF'
import sys, os
sys.path.insert(0, os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
import math
from gossip import GossipCluster, ALIVE, SUSPECT, DEAD


def test_convergence_64_nodes():
    n = 64
    c = GossipCluster(n=n, fanout=3, seed=99)
    c.kill(31)
    bound = math.ceil(math.log2(n)) + 2  # = 6+2=8
    rounds = c.round_until_all_know(31, max_rounds=bound)
    assert rounds <= bound, f"64-node convergence took {rounds} > {bound}"


def test_multiple_failures_propagate():
    c = GossipCluster(n=16, fanout=3, seed=10)
    c.kill(3)
    c.kill(7)
    for _ in range(10):
        c.tick()
    for failed_id in (3, 7):
        knowing = c.knows_about_failure(failed_id)
        live_nodes = set(range(16)) - {3, 7}
        assert len(knowing) >= len(live_nodes) * 0.9, \
            f"At least 90% of live nodes must know about node {failed_id}"


def test_incarnation_prevents_stale_dead():
    c = GossipCluster(n=4, fanout=3, seed=5)
    # Mark node 2 as SUSPECT in all views
    for v in c.view.values():
        v[2].state = SUSPECT
        v[2].incarnation = 1
        v[2].suspect_since = 0
    # Node 2 refutes with higher incarnation
    c.view[2][2].state = ALIVE
    c.view[2][2].incarnation = 2
    for _ in range(5):
        c.tick()
    # After refutation, node 2 should be ALIVE again
    state = c.state_of(2)
    assert state == ALIVE, f"Node 2 should be ALIVE after refutation, got {state}"
PYEOF

if $PYTEST tests/ "$HIDDEN_DIR/" -q 2>&1; then
    echo
    echo "Gossip convergence verified. Flag:"
    echo
    echo "    $FLAG"
else
    fail "tests failed — fix gossip.py and retry"
fi
