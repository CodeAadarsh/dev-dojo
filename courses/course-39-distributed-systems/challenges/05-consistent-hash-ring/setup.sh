#!/usr/bin/env bash
# setup.sh — plants the consistent hash ring challenge
set -euo pipefail

WORK="$HOME/.kube-dojo-work/course-39/05-consistent-hash-ring"
mkdir -p "$WORK/tests"

if [ ! -f "$WORK/hash_ring.py" ]; then
cat > "$WORK/hash_ring.py" << 'PYEOF'
# hash_ring.py — implement ConsistentHashRing with virtual nodes
import bisect
import hashlib
from typing import Optional


class ConsistentHashRing:
    """
    Consistent hash ring with virtual nodes.

    Args:
        virtual_nodes: number of virtual nodes per unit of capacity (default 150)
    """

    def __init__(self, virtual_nodes: int = 150):
        self.virtual_nodes = virtual_nodes
        # ring: sorted list of (position: int, node_name: str)
        # nodes: dict of node_name → capacity
        raise NotImplementedError("initialise self.ring and self.nodes")

    def _hash(self, key: str) -> int:
        """Return a 32-bit hash of key."""
        raise NotImplementedError

    def add_node(self, node_name: str, capacity: int = 1) -> None:
        """
        Add a node to the ring.
        Create virtual_nodes × capacity positions, each hashed from f"{node_name}:{i}".
        Insert each (position, node_name) into self.ring maintaining sorted order.
        """
        raise NotImplementedError

    def remove_node(self, node_name: str) -> None:
        """
        Remove all virtual positions for node_name from the ring.
        Also remove from self.nodes.
        """
        raise NotImplementedError

    def get_node(self, key: str) -> Optional[str]:
        """
        Return the node responsible for key.
        Hash the key, find the first ring position >= hash (wrap to ring[0] if none).
        Return None if the ring is empty.
        """
        raise NotImplementedError
PYEOF
fi

cat > "$WORK/tests/__init__.py" << 'PYEOF'
PYEOF

cat > "$WORK/tests/test_hash_ring.py" << 'PYEOF'
import sys, os
sys.path.insert(0, os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
import pytest
from hash_ring import ConsistentHashRing


def test_deterministic_assignment():
    ring = ConsistentHashRing(virtual_nodes=100)
    ring.add_node("a")
    ring.add_node("b")
    ring.add_node("c")
    assert ring.get_node("hello") == ring.get_node("hello")


def test_all_nodes_receive_keys():
    ring = ConsistentHashRing(virtual_nodes=150)
    ring.add_node("a")
    ring.add_node("b")
    ring.add_node("c")
    assigned = {ring.get_node(str(i)) for i in range(1000)}
    assert assigned == {"a", "b", "c"}


def test_add_node_moves_fraction_of_keys():
    ring = ConsistentHashRing(virtual_nodes=150)
    ring.add_node("a")
    ring.add_node("b")
    ring.add_node("c")
    keys = [str(i) for i in range(10000)]
    before = {k: ring.get_node(k) for k in keys}
    ring.add_node("d")
    after = {k: ring.get_node(k) for k in keys}
    moved = sum(1 for k in keys if before[k] != after[k])
    fraction = moved / len(keys)
    assert fraction <= 0.35, f"Too many keys moved: {fraction:.2%} (expected ~25%)"


def test_remove_node_moves_fraction_of_keys():
    ring = ConsistentHashRing(virtual_nodes=150)
    ring.add_node("a")
    ring.add_node("b")
    ring.add_node("c")
    ring.add_node("d")
    keys = [str(i) for i in range(10000)]
    before = {k: ring.get_node(k) for k in keys}
    ring.remove_node("d")
    after = {k: ring.get_node(k) for k in keys}
    moved = sum(1 for k in keys if before[k] != after[k] and before[k] != "d")
    assert moved == 0, f"Only d's keys should move; {moved} extra keys moved"


def test_load_distribution():
    ring = ConsistentHashRing(virtual_nodes=150)
    ring.add_node("a")
    ring.add_node("b")
    ring.add_node("c")
    keys = [f"user:{i}" for i in range(10000)]
    counts = {"a": 0, "b": 0, "c": 0}
    for k in keys:
        counts[ring.get_node(k)] += 1
    total = sum(counts.values())
    for node, count in counts.items():
        load = count / total
        assert 0.22 <= load <= 0.45, f"Node {node}: load {load:.2%} outside ±15% of 33%"


def test_empty_ring():
    ring = ConsistentHashRing()
    assert ring.get_node("any_key") is None


def test_single_node():
    ring = ConsistentHashRing()
    ring.add_node("only")
    assert ring.get_node("any_key") == "only"
    assert ring.get_node("other_key") == "only"
PYEOF

echo
echo "Work directory : $WORK"
echo "Task           : implement ConsistentHashRing in hash_ring.py"
echo
echo "Quick start    : cd $WORK && python3 -m venv .venv && . .venv/bin/activate && pip install pytest"
echo "Run tests      : .venv/bin/pytest tests/ -v"
echo "Verify + flag  : bash courses/course-39-distributed-systems/challenges/05-consistent-hash-ring/verify.sh"
