#!/usr/bin/env bash
# setup.sh — plants the Raft log replication skeleton
set -euo pipefail

WORK="$HOME/.kube-dojo-work/course-39/03-raft-log-replication"
mkdir -p "$WORK/tests"

# ── raft_node.py — builds on election skeleton, adds log replication stubs ────
if [ ! -f "$WORK/raft_node.py" ]; then
cat > "$WORK/raft_node.py" << 'PYEOF'
# raft_node.py — Raft with leader election (complete) + log replication (implement)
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
    prev_log_index: int = -1
    prev_log_term: int = 0
    entries: List[LogEntry] = field(default_factory=list)
    leader_commit: int = -1


@dataclass
class AppendEntriesReply:
    term: int
    success: bool
    follower_id: int
    match_index: int = -1


class RaftNode:
    def __init__(self, node_id: int, peers: List[int]):
        self.id = node_id
        self.peers = peers
        self.n = len(peers) + 1
        # Persistent state
        self.state = FOLLOWER
        self.current_term = 0
        self.voted_for: Optional[int] = None
        self.log: List[LogEntry] = []
        # Volatile state
        self.commit_index = -1
        self.last_applied = -1
        self.votes_received: set = set()
        self.ticks_since_heartbeat = 0
        self.election_timeout = self._random_timeout()
        # Leader-only volatile state
        self.next_index: Dict[int, int] = {}   # peer_id → next index to send
        self.match_index: Dict[int, int] = {}  # peer_id → highest replicated index
        self._outbox: List[tuple] = []

    def _random_timeout(self) -> int:
        return random.randint(150, 300)

    def _last_log_index(self) -> int:
        return len(self.log) - 1

    def _last_log_term(self) -> int:
        return self.log[-1].term if self.log else 0

    def _send(self, target_id: int, msg) -> None:
        self._outbox.append((target_id, msg))

    def _majority(self) -> int:
        return self.n // 2 + 1

    # ── Election (complete — do not modify) ──────────────────────────────────

    def tick(self) -> None:
        if self.state == LEADER:
            self.ticks_since_heartbeat += 1
            if self.ticks_since_heartbeat % 50 == 0:
                self._send_heartbeats()
        else:
            self.ticks_since_heartbeat += 1
            if self.ticks_since_heartbeat >= self.election_timeout:
                self.start_election()

    def _send_heartbeats(self) -> None:
        for peer in self.peers:
            prev_idx = self.next_index.get(peer, len(self.log)) - 1
            prev_term = self.log[prev_idx].term if 0 <= prev_idx < len(self.log) else 0
            entries_to_send = self.log[prev_idx + 1:]
            self._send(peer, AppendEntriesMsg(
                term=self.current_term,
                leader_id=self.id,
                prev_log_index=prev_idx,
                prev_log_term=prev_term,
                entries=list(entries_to_send),
                leader_commit=self.commit_index,
            ))

    def start_election(self) -> None:
        self.state = CANDIDATE
        self.current_term += 1
        self.voted_for = self.id
        self.votes_received = {self.id}
        self.ticks_since_heartbeat = 0
        self.election_timeout = self._random_timeout()
        for peer in self.peers:
            self._send(peer, RequestVoteMsg(
                term=self.current_term,
                candidate_id=self.id,
                last_log_index=self._last_log_index(),
                last_log_term=self._last_log_term(),
            ))

    def handle_request_vote(self, msg: RequestVoteMsg) -> None:
        if msg.term > self.current_term:
            self.current_term = msg.term
            self.state = FOLLOWER
            self.voted_for = None
        vote_granted = False
        if msg.term >= self.current_term:
            already_voted = (self.voted_for is not None and
                             self.voted_for != msg.candidate_id)
            if not already_voted:
                log_ok = (
                    msg.last_log_term > self._last_log_term() or
                    (msg.last_log_term == self._last_log_term() and
                     msg.last_log_index >= self._last_log_index())
                )
                if log_ok:
                    self.voted_for = msg.candidate_id
                    vote_granted = True
        self._send(msg.candidate_id, RequestVoteReply(
            term=self.current_term,
            vote_granted=vote_granted,
            voter_id=self.id,
        ))

    def handle_request_vote_response(self, msg: RequestVoteReply) -> None:
        if msg.term > self.current_term:
            self.current_term = msg.term
            self.state = FOLLOWER
            self.voted_for = None
            return
        if self.state != CANDIDATE:
            return
        if msg.vote_granted:
            self.votes_received.add(msg.voter_id)
            if len(self.votes_received) >= self._majority():
                self.become_leader()

    def become_leader(self) -> None:
        self.state = LEADER
        self.votes_received = set()
        # Initialize leader volatile state
        for peer in self.peers:
            self.next_index[peer] = len(self.log)
            self.match_index[peer] = -1
        self._send_heartbeats()

    # ── Log Replication (implement these) ────────────────────────────────────

    def replicate(self, command: str) -> None:
        """
        Leader appends a new entry and sends AppendEntries to all peers.
        Only valid when self.state == LEADER.

        Steps:
          1. Append LogEntry(term=current_term, command=command) to self.log
          2. For each peer: send AppendEntries with correct prevLogIndex/prevLogTerm
             and entries starting from next_index[peer]
        """
        raise NotImplementedError("implement replicate")

    def handle_append_entries(self, msg: AppendEntriesMsg) -> None:
        """
        Process AppendEntries (heartbeat or replication).

        Rules:
          1. If msg.term < current_term: reply failure
          2. If msg.term >= current_term: reset election timer, state=FOLLOWER
          3. If msg.term > current_term: update term, clear voted_for
          4. Consistency check: if prev_log_index >= 0 and
               (len(log) <= prev_log_index or log[prev_log_index].term != prev_log_term):
             reply failure with match_index=-1
          5. For each new entry in msg.entries:
               - If conflict (same index, different term): truncate log at that index
               - Append entry if not already present
          6. If msg.leader_commit > commit_index:
               commit_index = min(msg.leader_commit, len(log) - 1)
          7. Reply success with match_index = prev_log_index + len(msg.entries)
        """
        raise NotImplementedError("implement handle_append_entries")

    def handle_append_entries_response(self, msg: AppendEntriesReply) -> None:
        """
        Process a follower's response to AppendEntries.

        If msg.term > current_term: step down.
        If success:
          Update next_index[msg.follower_id] = msg.match_index + 1
          Update match_index[msg.follower_id] = msg.match_index
          Try to advance commit_index:
            Find the highest index N such that:
              - N > commit_index
              - log[N].term == current_term
              - majority of match_index values >= N
        If not success:
          Decrement next_index[msg.follower_id] by 1 (min 0)
          Retry AppendEntries for this peer
        """
        raise NotImplementedError("implement handle_append_entries_response")
PYEOF
fi

# ── raft_simulator.py ─────────────────────────────────────────────────────────
cat > "$WORK/raft_simulator.py" << 'PYEOF'
import random
from raft_node import (RaftNode, RequestVoteMsg, RequestVoteReply,
                       AppendEntriesMsg, AppendEntriesReply)


class RaftCluster:
    def __init__(self, n: int, seed: int = 42):
        random.seed(seed)
        all_ids = list(range(n))
        self.nodes = {
            i: RaftNode(i, [j for j in all_ids if j != i])
            for i in all_ids
        }
        self.partitioned: set = set()
        self.dead: set = set()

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
                    elif isinstance(msg, AppendEntriesReply):
                        target.handle_append_entries_response(msg)

    def leaders(self) -> list:
        return [n for n in self.nodes.values()
                if n.id not in self.dead and n.state == "LEADER"]

    def replicate_on_leader(self, command: str):
        leaders = self.leaders()
        if not leaders:
            raise RuntimeError("No leader to replicate on")
        leaders[0].replicate(command)
PYEOF

# ── tests/test_replication.py ─────────────────────────────────────────────────
cat > "$WORK/tests/__init__.py" << 'PYEOF'
PYEOF

cat > "$WORK/tests/test_replication.py" << 'PYEOF'
import sys, os
sys.path.insert(0, os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
import pytest
from raft_simulator import RaftCluster
from raft_node import LEADER


def stable_cluster(n=5, seed=1):
    c = RaftCluster(n, seed=seed)
    c.tick(400)
    assert len(c.leaders()) == 1, "Need stable leader for replication tests"
    return c


def test_single_entry_replicated():
    c = stable_cluster()
    c.replicate_on_leader("x=1")
    c.tick(200)
    for node in c.nodes.values():
        if node.id not in c.dead:
            assert len(node.log) >= 1
            assert any(e.command == "x=1" for e in node.log)


def test_commit_index_advances_on_quorum():
    c = stable_cluster()
    c.replicate_on_leader("x=1")
    c.tick(200)
    leader = c.leaders()[0]
    assert leader.commit_index >= 0, "Leader must advance commit_index after quorum"


def test_follower_repairs_after_partition():
    c = stable_cluster(seed=2)
    leader_id = c.leaders()[0].id
    # Partition one follower
    follower_id = next(i for i in range(5) if i != leader_id)
    c.partition(follower_id)
    c.replicate_on_leader("a=1")
    c.replicate_on_leader("a=2")
    c.tick(200)
    c.heal(follower_id)
    c.tick(300)
    # Follower should catch up
    follower = c.nodes[follower_id]
    assert any(e.command == "a=2" for e in follower.log), \
        "Follower must receive missed entries after partition heals"


def test_stale_leader_rejected():
    c = stable_cluster(seed=3)
    old_leader = c.leaders()[0]
    old_leader_id = old_leader.id
    c.kill(old_leader_id)
    c.tick(500)
    new_leaders = c.leaders()
    assert len(new_leaders) == 1
    new_term = new_leaders[0].current_term

    # Old leader with stale term tries to send AppendEntries
    from raft_node import AppendEntriesMsg
    stale_msg = AppendEntriesMsg(term=old_leader.current_term, leader_id=old_leader_id)
    target = next(n for n in c.nodes.values()
                  if n.id not in c.dead and n.id not in c.partitioned and n.id != old_leader_id)
    target.handle_append_entries(stale_msg)
    outbox = list(target._outbox)
    target._outbox.clear()
    # Should have replied with success=False or term update
    if outbox:
        reply = outbox[0][1]
        from raft_node import AppendEntriesReply
        if isinstance(reply, AppendEntriesReply):
            assert not reply.success or reply.term >= new_term
PYEOF

echo
echo "Work directory : $WORK"
echo "Task           : implement replicate(), handle_append_entries(), handle_append_entries_response()"
echo
echo "Quick start    : cd $WORK && python3 -m venv .venv && . .venv/bin/activate && pip install pytest"
echo "Run tests      : .venv/bin/pytest tests/ -v"
echo "Verify + flag  : bash courses/course-39-distributed-systems/challenges/03-raft-log-replication/verify.sh"
