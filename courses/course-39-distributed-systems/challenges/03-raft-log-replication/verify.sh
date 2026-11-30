#!/usr/bin/env bash
# verify.sh — verifier for challenge 03-raft-log-replication
set -uo pipefail

WORK="$HOME/.kube-dojo-work/course-39/03-raft-log-replication"
FLAG='KUBE{log_matching_property_ensures_safety}'

fail() { echo "FAIL: $1"; exit 1; }

[ -d "$WORK" ] || fail "work directory missing — run setup.sh first"
[ -f "$WORK/raft_node.py" ] || fail "raft_node.py not found"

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

cat > "$HIDDEN_DIR/test_hidden_replication.py" << 'PYEOF'
"""Hidden log replication safety tests."""
import sys, os
sys.path.insert(0, os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
from raft_simulator import RaftCluster
from raft_node import LEADER, LogEntry


def stable(n=5, seed=1):
    c = RaftCluster(n, seed=seed)
    c.tick(400)
    assert len(c.leaders()) == 1
    return c


def test_committed_entries_survive_leader_crash():
    """An entry committed on a quorum must be present on the new leader after crash."""
    c = stable(seed=7)
    c.replicate_on_leader("important=1")
    c.tick(300)  # let it commit on quorum
    leader = c.leaders()[0]
    assert leader.commit_index >= 0, "Entry must be committed before crash"

    c.kill(leader.id)
    c.tick(600)
    new_leaders = c.leaders()
    assert len(new_leaders) == 1
    new_leader = new_leaders[0]
    assert any(e.command == "important=1" for e in new_leader.log), \
        "Committed entry must be present on new leader"


def test_log_matching_property():
    """
    If two nodes have an entry with the same (index, term),
    all preceding entries must be identical.
    """
    c = stable(seed=8)
    for cmd in ["a=1", "b=2", "c=3"]:
        c.replicate_on_leader(cmd)
        c.tick(100)

    alive_nodes = [n for n in c.nodes.values() if n.id not in c.dead]
    for i, na in enumerate(alive_nodes):
        for nb in alive_nodes[i+1:]:
            # Find common prefix
            min_len = min(len(na.log), len(nb.log))
            for idx in range(min_len):
                if na.log[idx].term == nb.log[idx].term:
                    # All prior entries must match
                    for prior in range(idx):
                        assert na.log[prior].command == nb.log[prior].command, \
                            f"Log Matching Property violated at index {prior}"


def test_no_committed_entry_overwritten():
    """commitIndex must never decrease."""
    c = stable(seed=9)
    c.replicate_on_leader("x=1")
    c.tick(200)
    leader = c.leaders()[0]
    committed = leader.commit_index

    # Force re-election
    c.kill(leader.id)
    c.tick(500)

    new_leaders = c.leaders()
    assert len(new_leaders) == 1
    new_leader = new_leaders[0]
    # New leader must have committed at least as many entries
    assert new_leader.commit_index >= committed or any(
        e.command == "x=1" for e in new_leader.log
    ), "Committed entries must not be lost after leader change"


def test_next_index_backs_up_on_conflict():
    """When AppendEntries fails (consistency check), nextIndex must back up."""
    c = stable(seed=11)
    leader = c.leaders()[0]
    follower_id = next(i for i in range(5) if i != leader.id)

    # Partition follower, replicate 3 entries
    c.partition(follower_id)
    for cmd in ["p=1", "p=2", "p=3"]:
        leader.replicate(cmd)
    c.tick(200)

    # Heal partition and tick — leader must back up nextIndex until follower catches up
    c.heal(follower_id)
    c.tick(500)

    follower = c.nodes[follower_id]
    assert len(follower.log) >= 3, \
        f"Follower must catch up after partition, got {len(follower.log)} entries"
PYEOF

if $PYTEST tests/ "$HIDDEN_DIR/" -q 2>&1; then
    echo
    echo "All Raft log replication tests passed. Flag:"
    echo
    echo "    $FLAG"
else
    fail "tests failed — fix raft_node.py and retry"
fi
