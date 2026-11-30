#!/usr/bin/env bash
# setup.sh — plants the Raft leader election skeleton
set -euo pipefail

WORK="$HOME/.kube-dojo-work/course-39/02-raft-leader-election"
mkdir -p "$WORK/tests"

# ── raft_node.py skeleton ─────────────────────────────────────────────────────
if [ ! -f "$WORK/raft_node.py" ]; then
cat > "$WORK/raft_node.py" << 'PYEOF'
# raft_node.py — implement the leader election portion of Raft
import random
from dataclasses import dataclass, field
from typing import Optional, List, Dict


FOLLOWER  = "FOLLOWER"
CANDIDATE = "CANDIDATE"
LEADER    = "LEADER"


@dataclass
class LogEntry:
    term: int
    command: str


@dataclass
class RequestVoteMsg:
    term: int
    candidate_id: int
    last_log_index: int
    last_log_term: int


@dataclass
class RequestVoteReply:
    term: int
    vote_granted: bool
    voter_id: int


@dataclass
class AppendEntriesMsg:
    term: int
    leader_id: int
    # simplified: no entries for election challenge


class RaftNode:
    """
    Single Raft node — leader election only.

    State (do not rename — tests access these directly):
      self.id              : int   node identifier (0-based)
      self.state           : str   FOLLOWER | CANDIDATE | LEADER
      self.current_term    : int   latest term seen
      self.voted_for       : Optional[int]  candidate voted for in current term
      self.log             : List[LogEntry]
      self.votes_received  : set   set of node_ids that voted for us
      self.election_timeout: int   ticks until election starts (randomized)
      self.ticks_since_heartbeat: int
    """

    def __init__(self, node_id: int, peers: List[int]):
        self.id = node_id
        self.peers = peers   # list of other node ids
        self.n = len(peers) + 1  # total cluster size

        self.state = FOLLOWER
        self.current_term = 0
        self.voted_for: Optional[int] = None
        self.log: List[LogEntry] = []
        self.votes_received: set = set()
        self.ticks_since_heartbeat = 0
        self.election_timeout = self._random_timeout()

        # Filled by simulator — do not modify
        self._outbox: List[tuple] = []  # (target_id, message) pairs

    def _random_timeout(self) -> int:
        """Return a random election timeout in [150, 300] ticks."""
        return random.randint(150, 300)

    def _last_log_index(self) -> int:
        return len(self.log) - 1

    def _last_log_term(self) -> int:
        if not self.log:
            return 0
        return self.log[-1].term

    def _send(self, target_id: int, msg) -> None:
        """Queue a message to target_id. Used by simulator."""
        self._outbox.append((target_id, msg))

    def tick(self) -> None:
        """
        Called once per simulated tick.
        If FOLLOWER or CANDIDATE: increment ticks_since_heartbeat.
        If ticks_since_heartbeat >= election_timeout: start_election().
        If LEADER: send heartbeats every 50 ticks (use ticks_since_heartbeat % 50 == 0).
        """
        raise NotImplementedError("implement tick")

    def start_election(self) -> None:
        """
        Transition to CANDIDATE:
          1. Increment current_term
          2. Vote for self (voted_for = self.id, votes_received = {self.id})
          3. Reset election timer
          4. Send RequestVoteMsg to all peers
        """
        raise NotImplementedError("implement start_election")

    def handle_request_vote(self, msg: RequestVoteMsg) -> None:
        """
        Process a RequestVote RPC from a candidate.
        Grant vote if:
          1. msg.term >= self.current_term
          2. voted_for is None or voted_for == msg.candidate_id
          3. candidate's log is at least as up-to-date:
               msg.last_log_term > self._last_log_term()
               OR (msg.last_log_term == self._last_log_term()
                   AND msg.last_log_index >= self._last_log_index())

        Side effects:
          - If msg.term > current_term: update term, revert to FOLLOWER, clear voted_for
          - Reply with RequestVoteReply to msg.candidate_id
        """
        raise NotImplementedError("implement handle_request_vote")

    def handle_request_vote_response(self, msg: RequestVoteReply) -> None:
        """
        Process a vote reply.
        - If msg.term > current_term: update term, revert to FOLLOWER
        - If still CANDIDATE and msg.vote_granted:
            add voter to votes_received
            if len(votes_received) >= majority: become LEADER, send heartbeats
        """
        raise NotImplementedError("implement handle_request_vote_response")

    def handle_append_entries(self, msg: AppendEntriesMsg) -> None:
        """
        Process a heartbeat/AppendEntries from the leader.
        - If msg.term >= current_term: reset election timer, revert to FOLLOWER
        - If msg.term > current_term: update current_term, clear voted_for
        """
        raise NotImplementedError("implement handle_append_entries")

    def become_leader(self) -> None:
        """Transition to LEADER. Send heartbeats to all peers."""
        self.state = LEADER
        self.votes_received = set()
        for peer in self.peers:
            self._send(peer, AppendEntriesMsg(term=self.current_term, leader_id=self.id))

    def _majority(self) -> int:
        return self.n // 2 + 1
PYEOF
fi

# ── raft_simulator.py ─────────────────────────────────────────────────────────
cat > "$WORK/raft_simulator.py" << 'PYEOF'
# raft_simulator.py — deterministic Raft election simulator
import random
from raft_node import RaftNode, RequestVoteMsg, RequestVoteReply, AppendEntriesMsg


class RaftCluster:
    """Single-threaded Raft cluster simulator with controllable partitions."""

    def __init__(self, n: int, seed: int = 42):
        random.seed(seed)
        all_ids = list(range(n))
        self.nodes = {
            i: RaftNode(i, [j for j in all_ids if j != i])
            for i in all_ids
        }
        self.partitioned: set = set()   # node ids that cannot receive messages
        self.dead: set = set()          # node ids that are stopped

    def partition(self, *node_ids):
        for nid in node_ids:
            self.partitioned.add(nid)

    def heal(self, *node_ids):
        for nid in node_ids:
            self.partitioned.discard(nid)

    def kill(self, node_id):
        self.dead.add(node_id)

    def tick(self, n_ticks: int = 1):
        for _ in range(n_ticks):
            for node in self.nodes.values():
                if node.id in self.dead:
                    continue
                node.tick()

            # deliver messages
            for node in self.nodes.values():
                if node.id in self.dead:
                    continue
                outbox = list(node._outbox)
                node._outbox.clear()
                for target_id, msg in outbox:
                    if target_id in self.dead:
                        continue
                    if target_id in self.partitioned or node.id in self.partitioned:
                        continue
                    target = self.nodes[target_id]
                    if isinstance(msg, RequestVoteMsg):
                        target.handle_request_vote(msg)
                    elif isinstance(msg, RequestVoteReply):
                        target.handle_request_vote_response(msg)
                    elif isinstance(msg, AppendEntriesMsg):
                        target.handle_append_entries(msg)

    def leaders(self) -> list:
        return [n for n in self.nodes.values()
                if n.id not in self.dead and n.state == "LEADER"]

    def max_term(self) -> int:
        return max(n.current_term for n in self.nodes.values()
                   if n.id not in self.dead)
PYEOF

# ── tests/test_election.py ────────────────────────────────────────────────────
cat > "$WORK/tests/__init__.py" << 'PYEOF'
PYEOF

cat > "$WORK/tests/test_election.py" << 'PYEOF'
import sys, os
sys.path.insert(0, os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
import pytest
from raft_simulator import RaftCluster
from raft_node import LEADER, FOLLOWER, CANDIDATE, LogEntry


def test_single_leader_elected():
    cluster = RaftCluster(5, seed=1)
    cluster.tick(400)
    leaders = cluster.leaders()
    assert len(leaders) == 1, f"Expected 1 leader, got {len(leaders)}: {[(l.id, l.current_term) for l in leaders]}"


def test_quorum_after_partition():
    cluster = RaftCluster(5, seed=2)
    cluster.partition(3, 4)   # 2 nodes isolated
    cluster.tick(400)
    leaders = cluster.leaders()
    assert len(leaders) == 1, f"Expected leader in majority partition, got {len(leaders)}"
    assert leaders[0].id not in {3, 4}


def test_re_election_after_leader_crash():
    cluster = RaftCluster(5, seed=3)
    cluster.tick(400)
    leaders = cluster.leaders()
    assert len(leaders) == 1
    old_leader_id = leaders[0].id
    old_term = leaders[0].current_term

    cluster.kill(old_leader_id)
    cluster.tick(400)

    new_leaders = cluster.leaders()
    assert len(new_leaders) == 1
    assert new_leaders[0].current_term > old_term


def test_term_monotonically_increases():
    cluster = RaftCluster(5, seed=4)
    term_snapshots = []
    for _ in range(10):
        cluster.tick(50)
        term_snapshots.append(cluster.max_term())
    for i in range(1, len(term_snapshots)):
        assert term_snapshots[i] >= term_snapshots[i-1], "Terms must never decrease"


def test_no_two_leaders_same_term():
    cluster = RaftCluster(5, seed=5)
    # Run many elections, check at each point
    for _ in range(50):
        cluster.tick(10)
        leaders = cluster.leaders()
        terms = [l.current_term for l in leaders]
        # No two leaders should have the same term
        assert len(terms) == len(set(terms)), f"Two leaders in same term: {terms}"
PYEOF

echo
echo "Work directory : $WORK"
echo "Task           : implement tick(), start_election(), handle_request_vote(),"
echo "                 handle_request_vote_response(), handle_append_entries() in raft_node.py"
echo
echo "Quick start    : cd $WORK && python3 -m venv .venv && . .venv/bin/activate && pip install pytest"
echo "Run tests      : .venv/bin/pytest tests/ -v"
echo "Verify + flag  : bash courses/course-39-distributed-systems/challenges/02-raft-leader-election/verify.sh"
