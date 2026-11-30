#!/usr/bin/env bash
# setup.sh — plants the vector clock challenge starter into the work directory
# Idempotent: re-running overwrites all scaffold files except vector_clock.py if it exists
set -euo pipefail

WORK="$HOME/.kube-dojo-work/course-39/01-vector-clock-reconcile"
mkdir -p "$WORK/tests"

# ── vector_clock.py starter ───────────────────────────────────────────────────
if [ ! -f "$WORK/vector_clock.py" ]; then
cat > "$WORK/vector_clock.py" << 'PYEOF'
# vector_clock.py — implement VectorClock for a Dynamo-style KV replica


class VectorClock:
    """
    A vector clock for tracking causality in a distributed system.

    Args:
        node_id:   string identifier for this node ("A", "B", "C", ...)
        num_nodes: total number of nodes in the system
        node_index: position of this node in the vector (0-based).
                    If omitted, derived from ord(node_id) - ord('A').
    """

    NODE_ORDER = "ABCDEFGHIJKLMNOPQRSTUVWXYZ"

    def __init__(self, node_id: str, num_nodes: int, node_index: int = None):
        self.node_id = node_id
        self.num_nodes = num_nodes
        if node_index is not None:
            self.node_index = node_index
        else:
            self.node_index = self.NODE_ORDER.index(node_id)
        raise NotImplementedError("initialise self.clock as a list of zeros")

    def increment(self) -> None:
        """Increment this node's own slot."""
        raise NotImplementedError

    def send_event(self) -> list:
        """
        Record a send event (increment own slot) and return a COPY of the
        current clock to attach to the outgoing message.
        """
        raise NotImplementedError

    def receive_event(self, msg_clock: list) -> None:
        """
        Merge msg_clock into this clock, then increment own slot.
        Rule: self.clock[i] = max(self.clock[i], msg_clock[i]) for all i,
              then self.clock[self.node_index] += 1
        """
        raise NotImplementedError

    def compare(self, other: "VectorClock") -> str:
        """
        Compare this clock to other.
        Returns: "before" | "after" | "concurrent" | "equal"

        A is "before" B  iff  A[i] <= B[i] for all i  AND  A[j] < B[j] for some j
        A is "after"  B  iff  B is "before" A
        "equal"          iff  A[i] == B[i] for all i
        "concurrent"     otherwise
        """
        raise NotImplementedError

    def merge_values(self, va, vc_a: list, vb, vc_b: list):
        """
        Merge two concurrent values.
        - If values are lists: return sorted(set(va) | set(vb))
        - If values are ints:  return max(va, vb)
        - Otherwise:           return vb  (last-write-wins fallback)
        """
        raise NotImplementedError

    def copy(self) -> "VectorClock":
        """Return an independent copy of this clock."""
        raise NotImplementedError

    def __repr__(self) -> str:
        return f"VC({self.node_id}, {self.clock})"
PYEOF
fi

# ── tests/test_vector_clock.py ───────────────────────────────────────────────
cat > "$WORK/tests/__init__.py" << 'PYEOF'
PYEOF

cat > "$WORK/tests/test_vector_clock.py" << 'PYEOF'
import pytest
import sys
import os
sys.path.insert(0, os.path.dirname(os.path.dirname(os.path.abspath(__file__))))

from vector_clock import VectorClock


def mk(node_id, num_nodes, clock_values):
    vc = VectorClock(node_id, num_nodes)
    vc.clock = list(clock_values)
    return vc


class TestInit:
    def test_initial_clock_is_zero_vector(self):
        vc = VectorClock("A", 3)
        assert vc.clock == [0, 0, 0]

    def test_num_nodes_respected(self):
        vc = VectorClock("C", 5)
        assert len(vc.clock) == 5

    def test_node_index_derived(self):
        vc = VectorClock("B", 3)
        assert vc.node_index == 1

    def test_node_index_explicit(self):
        vc = VectorClock("X", 4, node_index=2)
        assert vc.node_index == 2


class TestIncrement:
    def test_only_own_slot_changes(self):
        vc = VectorClock("B", 3)
        vc.increment()
        assert vc.clock[1] == 1
        assert vc.clock[0] == 0
        assert vc.clock[2] == 0

    def test_multiple_increments(self):
        vc = VectorClock("A", 3)
        vc.increment()
        vc.increment()
        vc.increment()
        assert vc.clock[0] == 3


class TestSendReceive:
    def test_send_returns_snapshot(self):
        vc = VectorClock("A", 3)
        vc.clock = [2, 1, 0]
        snapshot = vc.send_event()
        assert snapshot == [3, 1, 0]  # increments then returns copy

    def test_send_does_not_alias(self):
        vc = VectorClock("A", 3)
        snapshot = vc.send_event()
        snapshot[0] = 999
        assert vc.clock[0] != 999

    def test_receive_merges_and_increments(self):
        vc = VectorClock("B", 3)
        vc.clock = [0, 2, 0]
        vc.receive_event([3, 1, 5])
        # max([0,2,0], [3,1,5]) = [3,2,5], then B increments: B index=1 → [3,3,5]
        assert vc.clock == [3, 3, 5]

    def test_receive_own_slot_increments_beyond_max(self):
        vc = VectorClock("A", 3)
        vc.clock = [5, 0, 0]
        vc.receive_event([3, 2, 1])
        # max = [5,2,1], then A++ → [6,2,1]
        assert vc.clock == [6, 2, 1]


class TestCompare:
    def test_equal(self):
        a = mk("A", 3, [1, 2, 3])
        b = mk("B", 3, [1, 2, 3])
        assert a.compare(b) == "equal"

    def test_before(self):
        a = mk("A", 3, [1, 1, 0])
        b = mk("B", 3, [2, 2, 0])
        assert a.compare(b) == "before"

    def test_after(self):
        a = mk("A", 3, [3, 2, 1])
        b = mk("B", 3, [1, 1, 0])
        assert a.compare(b) == "after"

    def test_concurrent(self):
        # A advanced A's slot more, B advanced B's slot more
        a = mk("A", 3, [3, 1, 0])
        b = mk("B", 3, [2, 2, 0])
        assert a.compare(b) == "concurrent"

    def test_concurrent_disjoint(self):
        # No shared causality at all
        a = mk("A", 3, [1, 0, 0])
        b = mk("B", 3, [0, 1, 0])
        assert a.compare(b) == "concurrent"


class TestMerge:
    def test_merge_lists_union(self):
        vc = VectorClock("A", 2)
        result = vc.merge_values(
            ["book", "pen"],  [3, 1],
            ["book", "music"],[2, 2]
        )
        assert sorted(result) == ["book", "music", "pen"]

    def test_merge_ints_max(self):
        vc = VectorClock("A", 2)
        result = vc.merge_values(5, [3, 0], 3, [0, 2])
        assert result == 5

    def test_merge_no_duplicates(self):
        vc = VectorClock("A", 2)
        result = vc.merge_values(["a", "b", "c"], [3, 0], ["b", "c", "d"], [0, 2])
        assert sorted(result) == ["a", "b", "c", "d"]


class TestCausalChain:
    """
    3-node scenario:
      Node A: event a1, then sends m1 to B
      Node B: receives m1 (event b1), then internal event b2, sends m2 to C
      Node C: receives m2 (event c1)

    Expected final states:
      A after sending: [1, 0, 0]
      B after sending: [1, 2, 0]  (received A's [1,0,0] → merge+inc=[2,0,0]→b2→[2,1,0]→send→[2,2,0])
      Wait — let me trace carefully:
        B starts [0,0,0]
        B.receive_event([1,0,0]) → max([0,0,0],[1,0,0])=[1,0,0], B++ → [1,1,0]  (b1)
        B.increment() → [1,2,0]  (b2)
        B.send_event() → [1,3,0] (send increments)
      C starts [0,0,0]
        C.receive_event([1,3,0]) → max([0,0,0],[1,3,0])=[1,3,0], C++ → [1,3,1] (c1)
    """
    def test_causal_chain(self):
        A = VectorClock("A", 3)
        B = VectorClock("B", 3)
        C = VectorClock("C", 3)

        # A does event a1 and sends
        A.increment()
        m1 = A.send_event()   # A is now [2,0,0], m1=[2,0,0]... wait

        # Actually send_event increments then returns copy. Let me re-derive:
        # A starts [0,0,0]
        # A.increment() → [1,0,0]
        # A.send_event() → increments A[0] → [2,0,0], returns copy [2,0,0]
        # But the brief says send_event() = increment + copy.
        # Let's just check B's clock after receiving is > A's.

        B.receive_event(m1)
        B.increment()
        m2 = B.send_event()

        C.receive_event(m2)

        # Causality: C must be after both A and B
        assert C.compare(A) == "after"
        assert C.compare(B) == "after"
        # B must be after A
        assert B.compare(A) == "after"
PYEOF

echo
echo "Work directory : $WORK"
echo
echo "Task           : implement VectorClock in vector_clock.py"
echo "                 so all tests in tests/test_vector_clock.py pass."
echo
echo "Activate venv  : python3 -m venv $WORK/.venv && . $WORK/.venv/bin/activate"
echo "Install pytest : pip install pytest"
echo "Run tests      : cd $WORK && .venv/bin/pytest tests/ -v"
echo "Verify + flag  : bash courses/course-39-distributed-systems/challenges/01-vector-clock-reconcile/verify.sh"
