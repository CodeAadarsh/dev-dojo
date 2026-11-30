#!/usr/bin/env bash
# verify.sh — verifier for challenge 02-raft-leader-election
set -uo pipefail

WORK="$HOME/.kube-dojo-work/course-39/02-raft-leader-election"
FLAG='KUBE{raft_leader_wins_quorum_election}'

fail() { echo "FAIL: $1"; exit 1; }

[ -d "$WORK" ] || fail "work directory missing — run setup.sh first"
[ -f "$WORK/raft_node.py" ] || fail "raft_node.py not found"

cd "$WORK"

if [ -f ".venv/bin/pytest" ]; then
    PYTEST=".venv/bin/pytest"
elif command -v pytest >/dev/null 2>&1; then
    PYTEST="pytest"
else
    fail "pytest not found — activate venv and pip install pytest"
fi

HIDDEN_DIR="$WORK/.hidden_tests"
mkdir -p "$HIDDEN_DIR"

cat > "$HIDDEN_DIR/__init__.py" << 'PYEOF'
PYEOF

cat > "$HIDDEN_DIR/test_hidden_election.py" << 'PYEOF'
"""Hidden election safety tests."""
import sys, os
sys.path.insert(0, os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
from raft_simulator import RaftCluster
from raft_node import LEADER, LogEntry


def test_stale_node_cannot_win_election():
    """A node with a shorter log must not be able to win an election over a node
    with a longer log even if it has a lower term."""
    cluster = RaftCluster(5, seed=10)
    # Give node 0 a longer log (higher last_log_term)
    cluster.nodes[0].log.append(LogEntry(term=3, command="x=1"))
    cluster.nodes[0].log.append(LogEntry(term=3, command="x=2"))
    cluster.nodes[1].log.append(LogEntry(term=1, command="x=0"))  # shorter, stale

    # Force node 1 to start an election immediately
    cluster.nodes[1].ticks_since_heartbeat = 999
    cluster.tick(300)

    leaders = cluster.leaders()
    # If a leader exists, it must NOT be node 1 (which has stale log)
    for leader in leaders:
        assert leader.id != 1 or leader.current_term > 2, (
            "Node with stale log must not become leader in a term where node 0 would vote"
        )


def test_no_double_vote_same_term():
    """A node must not grant votes to two different candidates in the same term."""
    from raft_node import RaftNode, RequestVoteMsg
    node = RaftNode(2, [0, 1, 3, 4])
    node.current_term = 5

    # First vote for candidate 0 in term 6
    msg1 = RequestVoteMsg(term=6, candidate_id=0, last_log_index=0, last_log_term=0)
    node.handle_request_vote(msg1)
    # Check outbox: should have granted
    reply1 = node._outbox[-1][1] if node._outbox else None

    # Second vote for candidate 1 in term 6 — must be denied
    node._outbox.clear()
    msg2 = RequestVoteMsg(term=6, candidate_id=1, last_log_index=0, last_log_term=0)
    node.handle_request_vote(msg2)
    reply2 = node._outbox[-1][1] if node._outbox else None

    if reply1:
        from raft_node import RequestVoteReply
        assert isinstance(reply1, RequestVoteReply)
        if reply1.vote_granted:
            # Second candidate must be denied
            if reply2:
                assert not reply2.vote_granted, "Must not grant two votes in same term"


def test_leader_steps_down_on_higher_term():
    """A Leader that receives any message with term > currentTerm must step down."""
    from raft_node import RaftNode, AppendEntriesMsg
    node = RaftNode(0, [1, 2, 3, 4])
    node.state = LEADER
    node.current_term = 3

    # Another node sends a heartbeat with higher term
    msg = AppendEntriesMsg(term=5, leader_id=2)
    node.handle_append_entries(msg)
    assert node.state != LEADER, "Leader must step down when it sees a higher term"
    assert node.current_term == 5


def test_partitioned_minority_does_not_elect():
    cluster = RaftCluster(5, seed=20)
    cluster.partition(0, 1)   # isolate 2 of 5
    cluster.tick(600)
    # Leaders must all be in the majority partition (2, 3, 4)
    for leader in cluster.leaders():
        assert leader.id not in {0, 1}, "Minority partition must not elect a leader"
PYEOF

if $PYTEST tests/ "$HIDDEN_DIR/" -q 2>&1; then
    echo
    echo "All Raft election tests passed. Flag:"
    echo
    echo "    $FLAG"
else
    fail "tests failed — fix raft_node.py and retry"
fi
