#!/usr/bin/env bash
# verify.sh — verifier for challenge 05-consistent-hash-ring
set -uo pipefail

WORK="$HOME/.kube-dojo-work/course-39/05-consistent-hash-ring"
FLAG='KUBE{consistent_hash_virtual_nodes_balance}'

fail() { echo "FAIL: $1"; exit 1; }

[ -d "$WORK" ] || fail "work directory missing — run setup.sh first"
[ -f "$WORK/hash_ring.py" ] || fail "hash_ring.py not found"

cd "$WORK"

if [ -f ".venv/bin/pytest" ]; then
    PYTEST=".venv/bin/pytest"
elif command -v pytest >/dev/null 2>&1; then
    PYTEST="pytest"
else
    fail "pytest not found — run: pip install pytest"
fi

HIDDEN_DIR="$WORK/.hidden_tests"
mkdir -p "$HIDDEN_DIR"

cat > "$HIDDEN_DIR/__init__.py" << 'PYEOF'
PYEOF

cat > "$HIDDEN_DIR/test_hidden_ring.py" << 'PYEOF'
import sys, os
sys.path.insert(0, os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
from hash_ring import ConsistentHashRing


def test_capacity_proportional_distribution():
    ring = ConsistentHashRing(virtual_nodes=150)
    ring.add_node("small", capacity=1)
    ring.add_node("large", capacity=2)
    keys = [f"k:{i}" for i in range(10000)]
    counts = {"small": 0, "large": 0}
    for k in keys:
        counts[ring.get_node(k)] += 1
    ratio = counts["large"] / counts["small"]
    assert 1.5 <= ratio <= 2.5, f"Large node should get ~2x keys, got ratio {ratio:.2f}"


def test_no_key_lost_after_add():
    ring = ConsistentHashRing(virtual_nodes=100)
    ring.add_node("a")
    ring.add_node("b")
    keys = [str(i) for i in range(5000)]
    before_nodes = {ring.get_node(k) for k in keys}
    ring.add_node("c")
    after_nodes = {ring.get_node(k) for k in keys}
    assert None not in after_nodes, "No key should be unmapped after add"


def test_node_removal_correctness():
    ring = ConsistentHashRing(virtual_nodes=100)
    ring.add_node("a")
    ring.add_node("b")
    ring.add_node("c")
    ring.remove_node("b")
    keys = [str(i) for i in range(5000)]
    for k in keys:
        node = ring.get_node(k)
        assert node in {"a", "c"}, f"Key {k} routed to removed node {node}"


def test_wraparound():
    ring = ConsistentHashRing(virtual_nodes=1)
    ring.add_node("only_node")
    # Force a key that hashes beyond the last ring position
    # With 1 vnode, ring has 1 position; any key should still resolve
    for i in range(100):
        assert ring.get_node(f"test:{i}") == "only_node"
PYEOF

if $PYTEST tests/ "$HIDDEN_DIR/" -q 2>&1; then
    echo
    echo "Consistent hash ring verified. Flag:"
    echo
    echo "    $FLAG"
else
    fail "tests failed — fix hash_ring.py and retry"
fi
