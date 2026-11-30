#!/usr/bin/env bash
# setup.sh — plants the gossip convergence challenge
set -euo pipefail

WORK="$HOME/.kube-dojo-work/course-39/08-gossip-convergence"
mkdir -p "$WORK/tests"

if [ ! -f "$WORK/gossip.py" ]; then
cat > "$WORK/gossip.py" << 'PYEOF'
# gossip.py — SWIM-style gossip cluster simulation
import random
from dataclasses import dataclass, field
from typing import Dict, Set, List


ALIVE   = "ALIVE"
SUSPECT = "SUSPECT"
DEAD    = "DEAD"

SUSPECT_TIMEOUT = 3   # rounds before SUSPECT transitions to DEAD


@dataclass
class NodeInfo:
    state: str = ALIVE
    incarnation: int = 0
    suspect_since: int = -1   # round when suspicion started (-1 = not suspected)


class GossipCluster:
    """
    Simulates a SWIM-style gossip cluster.

    Args:
        n:       number of nodes (ids: 0..n-1)
        fanout:  number of random peers to gossip to per round (default 3)
        seed:    random seed for reproducibility
    """

    def __init__(self, n: int, fanout: int = 3, seed: int = 42):
        self.n = n
        self.fanout = fanout
        self.rng = random.Random(seed)
        self.current_round = 0
        # Each node's view of the cluster membership
        # view[node_id][other_id] = NodeInfo
        self.view: Dict[int, Dict[int, NodeInfo]] = {
            i: {j: NodeInfo() for j in range(n)}
            for i in range(n)
        }
        self.dead_nodes: Set[int] = set()

    def kill(self, node_id: int) -> None:
        """
        Simulate a node crash. The dead node stops gossiping.
        Its direct neighbor (node_id - 1 mod n) detects the failure
        in the next tick and marks it as SUSPECT.
        """
        raise NotImplementedError("implement kill")

    def tick(self) -> None:
        """
        Run one gossip round.

        For each live node i (not in dead_nodes):
          1. Pick fanout random live peers (excluding self)
          2. For each peer j: merge i's view INTO j's view
                (j learns about all nodes i knows about)
          3. Apply SUSPECT timeout: if any SUSPECT node has been
             suspect for >= SUSPECT_TIMEOUT rounds, mark it DEAD
        """
        raise NotImplementedError("implement tick")

    def _merge_views(self, src_id: int, dst_id: int) -> None:
        """
        Merge src's membership info into dst.
        For each node k in src's view:
          - If src knows k is DEAD and dst doesn't: update dst to DEAD
          - If src's incarnation for k > dst's incarnation for k: update dst
          - ALIVE with higher incarnation overrides SUSPECT
        """
        raise NotImplementedError("implement _merge_views")

    def state_of(self, node_id: int) -> str:
        """
        Return the consensus state of node_id as seen by the majority of live nodes.
        A node is considered DEAD if the majority agrees.
        """
        raise NotImplementedError("implement state_of")

    def knows_about_failure(self, failed_id: int) -> Set[int]:
        """
        Return the set of live node_ids that know failed_id is SUSPECT or DEAD.
        """
        raise NotImplementedError("implement knows_about_failure")

    def round_until_all_know(self, failed_id: int, max_rounds: int = 50) -> int:
        """
        Run ticks until all live nodes know about failed_id being non-ALIVE.
        Returns the number of rounds taken. Raises AssertionError if max_rounds exceeded.
        """
        raise NotImplementedError("implement round_until_all_know")
PYEOF
fi

cat > "$WORK/tests/__init__.py" << 'PYEOF'
PYEOF

cat > "$WORK/tests/test_gossip.py" << 'PYEOF'
import sys, os
sys.path.insert(0, os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
import math, pytest
from gossip import GossipCluster, ALIVE, SUSPECT, DEAD


def test_basic_propagation():
    c = GossipCluster(n=8, fanout=3, seed=1)
    # Manually inject news into node 0: node 5 is suspect
    c.view[0][5].state = SUSPECT
    c.view[0][5].suspect_since = 0
    # After some rounds, all live nodes should know
    for _ in range(10):
        c.tick()
    knowing = c.knows_about_failure(5)
    assert 0 in knowing
    # Most nodes should know
    assert len(knowing) >= 6


def test_convergence_bound_16nodes():
    n = 16
    c = GossipCluster(n=n, fanout=3, seed=42)
    c.kill(7)
    bound = math.ceil(math.log2(n)) + 2  # = 4+2 = 6
    rounds = c.round_until_all_know(failed_id=7, max_rounds=bound)
    assert rounds <= bound, f"Convergence took {rounds} rounds, bound is {bound}"


def test_dead_node_not_gossiped():
    c = GossipCluster(n=8, fanout=3, seed=2)
    c.kill(3)
    # Tick many times
    for _ in range(20):
        c.tick()
    # Node 3 should not appear as knowing about anyone
    assert 3 not in c.knows_about_failure(0)


def test_suspect_timeout_to_dead():
    c = GossipCluster(n=4, fanout=3, seed=3)
    c.kill(1)
    from gossip import SUSPECT_TIMEOUT
    for _ in range(SUSPECT_TIMEOUT + 5):
        c.tick()
    state = c.state_of(1)
    assert state == DEAD, f"Node 1 should be DEAD after suspect timeout, got {state}"
PYEOF

echo
echo "Work directory : $WORK"
echo "Task           : implement GossipCluster in gossip.py"
echo
echo "Quick start    : cd $WORK && python3 -m venv .venv && . .venv/bin/activate && pip install pytest"
echo "Run tests      : .venv/bin/pytest tests/ -v"
echo "Verify + flag  : bash courses/course-39-distributed-systems/challenges/08-gossip-convergence/verify.sh"
