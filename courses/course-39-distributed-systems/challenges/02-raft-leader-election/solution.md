# Solution: Raft Leader Election

## Complete Implementation

```python
# raft_node.py — leader election (complete)
import random
from dataclasses import dataclass, field
from typing import Optional, List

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


class RaftNode:
    NODE_ORDER = "ABCDEFGHIJKLMNOPQRSTUVWXYZ"

    def __init__(self, node_id: int, peers: List[int]):
        self.id = node_id
        self.peers = peers
        self.n = len(peers) + 1
        self.state = FOLLOWER
        self.current_term = 0
        self.voted_for: Optional[int] = None
        self.log: List[LogEntry] = []
        self.votes_received: set = set()
        self.ticks_since_heartbeat = 0
        self.election_timeout = self._random_timeout()
        self._outbox: List[tuple] = []

    def _random_timeout(self) -> int:
        return random.randint(150, 300)

    def _last_log_index(self) -> int:
        return len(self.log) - 1

    def _last_log_term(self) -> int:
        return self.log[-1].term if self.log else 0

    def _send(self, target_id: int, msg) -> None:
        self._outbox.append((target_id, msg))

    def tick(self) -> None:
        if self.state == LEADER:
            self.ticks_since_heartbeat += 1
            if self.ticks_since_heartbeat % 50 == 0:
                for peer in self.peers:
                    self._send(peer, AppendEntriesMsg(
                        term=self.current_term, leader_id=self.id))
        else:
            self.ticks_since_heartbeat += 1
            if self.ticks_since_heartbeat >= self.election_timeout:
                self.start_election()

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
        # Step down if we see a higher term
        if msg.term > self.current_term:
            self.current_term = msg.term
            self.state = FOLLOWER
            self.voted_for = None

        vote_granted = False
        if msg.term >= self.current_term:
            already_voted = (self.voted_for is not None and
                             self.voted_for != msg.candidate_id)
            if not already_voted:
                # Check log up-to-dateness
                my_last_term  = self._last_log_term()
                my_last_index = self._last_log_index()
                log_ok = (
                    msg.last_log_term > my_last_term or
                    (msg.last_log_term == my_last_term and
                     msg.last_log_index >= my_last_index)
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

    def handle_append_entries(self, msg: AppendEntriesMsg) -> None:
        if msg.term >= self.current_term:
            if msg.term > self.current_term:
                self.current_term = msg.term
                self.voted_for = None
            self.state = FOLLOWER
            self.ticks_since_heartbeat = 0
            self.election_timeout = self._random_timeout()

    def become_leader(self) -> None:
        self.state = LEADER
        self.votes_received = set()
        for peer in self.peers:
            self._send(peer, AppendEntriesMsg(
                term=self.current_term, leader_id=self.id))

    def _majority(self) -> int:
        return self.n // 2 + 1
```

## Decision Walkthrough

### Why update term BEFORE vote grant check

If we see `msg.term > current_term`, we must update `current_term = msg.term` and clear `voted_for` before checking whether to grant the vote. This is because the vote grant check includes "voted_for is None" — after updating the term, we're in a new election, so `voted_for` should be cleared. If we checked first and updated after, we might incorrectly deny a vote based on a vote we granted in a previous term.

### Why log up-to-dateness uses term first, then index

Consider: Node A has log `[term=3, cmd=x]` and Node B has log `[term=1, cmd=a], [term=1, cmd=b]` (two entries). B has a longer log by index but A's last entry has a higher term. A's log is "more up-to-date" because it has content from a later leader. The term-first comparison correctly captures this: A's term 3 > B's term 1, so A wins regardless of index.

### Why randomized timeout breaks split votes

If all nodes had the same timeout, they'd all become Candidates simultaneously and split votes. With uniform random in [150, 300], the probability of two nodes timing out within the same tick is low. The node that times out first has a head start sending RequestVote before others time out, usually gathering a quorum before the split.

## Production Pitfalls

1. **Pre-vote extension**: in production Raft (etcd's implementation), nodes run a "pre-vote" check before actually incrementing their term. This prevents a partitioned node that repeatedly times out from disrupting the cluster with high term numbers when it re-joins.

2. **Leader lease reads**: a Raft leader can serve linearizable reads without contacting followers by using a "leader lease" — a time window during which the leader knows it's not deposed (no other leader could have been elected because the lease is shorter than the election timeout). This avoids the RTT cost of a quorum read.

3. **Persistent state**: `currentTerm`, `votedFor`, and the log must be persisted to durable storage before responding to any RPC. If a node crashes and restarts with these in memory only, it may grant votes twice in the same term or reuse a term number.
