# Solution: Raft Log Replication

## Complete Implementation (add to raft_node.py)

```python
def replicate(self, command: str) -> None:
    if self.state != LEADER:
        raise RuntimeError("Only the leader can replicate")
    entry = LogEntry(term=self.current_term, command=command)
    self.log.append(entry)
    for peer in self.peers:
        self._send_append_entries_to(peer)

def _send_append_entries_to(self, peer: int) -> None:
    next_idx = self.next_index.get(peer, len(self.log))
    prev_idx = next_idx - 1
    prev_term = self.log[prev_idx].term if 0 <= prev_idx < len(self.log) else 0
    entries = self.log[next_idx:]
    self._send(peer, AppendEntriesMsg(
        term=self.current_term,
        leader_id=self.id,
        prev_log_index=prev_idx,
        prev_log_term=prev_term,
        entries=list(entries),
        leader_commit=self.commit_index,
    ))

def handle_append_entries(self, msg: AppendEntriesMsg) -> None:
    if msg.term > self.current_term:
        self.current_term = msg.term
        self.voted_for = None
    if msg.term >= self.current_term:
        self.state = FOLLOWER
        self.ticks_since_heartbeat = 0
        self.election_timeout = self._random_timeout()

    if msg.term < self.current_term:
        self._send(msg.leader_id, AppendEntriesReply(
            term=self.current_term, success=False,
            follower_id=self.id, match_index=-1))
        return

    # Consistency check
    if msg.prev_log_index >= 0:
        if (msg.prev_log_index >= len(self.log) or
                self.log[msg.prev_log_index].term != msg.prev_log_term):
            self._send(msg.leader_id, AppendEntriesReply(
                term=self.current_term, success=False,
                follower_id=self.id, match_index=-1))
            return

    # Append entries, resolving conflicts
    insert_idx = msg.prev_log_index + 1
    for i, entry in enumerate(msg.entries):
        log_idx = insert_idx + i
        if log_idx < len(self.log):
            if self.log[log_idx].term != entry.term:
                self.log = self.log[:log_idx]  # truncate conflicting
                self.log.append(entry)
        else:
            self.log.append(entry)

    # Advance commit index
    if msg.leader_commit > self.commit_index:
        self.commit_index = min(msg.leader_commit, len(self.log) - 1)

    match_idx = msg.prev_log_index + len(msg.entries)
    self._send(msg.leader_id, AppendEntriesReply(
        term=self.current_term, success=True,
        follower_id=self.id, match_index=match_idx))

def handle_append_entries_response(self, msg: AppendEntriesReply) -> None:
    if msg.term > self.current_term:
        self.current_term = msg.term
        self.state = FOLLOWER
        self.voted_for = None
        return
    if self.state != LEADER:
        return

    if msg.success:
        self.match_index[msg.follower_id] = msg.match_index
        self.next_index[msg.follower_id] = msg.match_index + 1
        # Try to advance commit_index
        sorted_match = sorted(self.match_index.values())
        # median of matchIndex (quorum index)
        quorum_match = sorted_match[len(sorted_match) // 2]  # for n-1 peers
        # Actually: we need majority of ALL nodes, including leader itself
        all_match = sorted(list(self.match_index.values()) + [len(self.log) - 1])
        # majority = n//2+1 total; leader always has its own log
        majority_match = sorted(all_match)[-(self._majority() - 1) - 1] \
            if len(all_match) >= self._majority() - 1 else -1
        for n_idx in range(len(self.log) - 1, self.commit_index, -1):
            if (self.log[n_idx].term == self.current_term and
                    sum(1 for m in self.match_index.values() if m >= n_idx) + 1 >= self._majority()):
                self.commit_index = n_idx
                break
    else:
        # Back up nextIndex and retry
        peer = msg.follower_id
        self.next_index[peer] = max(0, self.next_index.get(peer, 0) - 1)
        self._send_append_entries_to(peer)
```

## Decision Walkthrough

### Why only commit entries from the current term

A new leader may have uncommitted entries from previous terms in its log (entries that were replicated to a minority but not committed). The leader must NOT directly commit these old-term entries even if they appear on a majority of nodes. The reason: a future leader might not have them (it passed the election restriction by having a higher-term entry at a later index). Directly committing them would violate the invariant.

The fix: the new leader appends a no-op entry in the current term (`command="NOOP"`). When this no-op entry commits (by quorum), all preceding entries implicitly commit via the Log Matching Property.

### Why truncation must precede append

If the follower has `[t1:a, t1:b, t1:CONFLICT]` and the leader sends entries starting with `[t2:c]` at index 2, we must delete `t1:CONFLICT` BEFORE appending `t2:c`. If we append first, we'd have `[t1:a, t1:b, t1:CONFLICT, t2:c]` — a corrupted log. The rule: find the first conflict, truncate everything from that index, then append.

### The commit_index advancement in handle_append_entries_response

We scan from the top of the log downward until we find the first index N where: (1) `log[N].term == currentTerm` and (2) a majority of nodes (leader + ≥ quorum-1 followers) have `matchIndex ≥ N`. This is O(logSize) per response, which is fine for correctness; production implementations maintain sorted match indices for O(log N) lookup.

## Production Pitfalls

1. **nextIndex binary search**: the naive backup-by-1 approach is O(follower-lag) RPCs to repair a severely lagged follower. Production implementations include the conflict term and first conflict index in the rejection reply, allowing the leader to skip entire terms.

2. **Log compaction interacts with nextIndex**: if a snapshot is taken at index S, `nextIndex` for a peer < S means the leader must send `InstallSnapshot` instead of `AppendEntries`. Forgetting this case causes "leader sends AppendEntries with prevLogIndex before snapshot base" errors.

3. **No-op entry on leader start**: etcd and other production Raft implementations immediately replicate a no-op entry on becoming leader. This commits any pending uncommitted entries from the previous term and also signals to clients (via the commit) that there's a new leader.
