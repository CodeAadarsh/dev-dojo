# Challenge 02 — Raft: Leader Election

The year is 2024. Your team is building a distributed configuration service (think etcd). The replication layer is based on Raft. The engineer who wrote the leader election module just left the company. The code has a subtle bug: the `requestVote` handler never checks whether the candidate's log is at least as up-to-date as the voter's. Under normal load, this bug is invisible. Under a partition followed by a leader crash, it allows a stale node to become leader and overwrite committed entries.

Your job: implement `requestVote` and the election timer correctly.

## Context

`setup.sh` plants a 5-node Raft skeleton in `~/.kube-dojo-work/course-39/02-raft-leader-election/`. The skeleton gives you:
- `RaftNode` class with all state variables
- Message passing simulation (in-memory, single-threaded with simulated delays)
- An `ElectionSimulator` that injects network partitions and node crashes
- Tests that verify your election logic

You implement:
1. `RaftNode.start_election()` — become Candidate, increment term, vote for self, send RequestVote to peers
2. `RaftNode.handle_request_vote(msg)` — grant or deny vote based on Raft rules
3. `RaftNode.handle_request_vote_response(msg)` — tally votes, become Leader if quorum
4. `RaftNode.reset_election_timer()` — randomize timeout in [150, 300] ms (simulated ticks)

### What `verify.sh` checks

1. A fresh 5-node cluster elects exactly one leader within 20 election ticks
2. Election with 2 nodes partitioned: 3 remaining nodes elect a leader (quorum)
3. After leader crash: remaining nodes re-elect a leader in a new term
4. Split vote: two Candidates with equal log → random timeout breaks tie within 3 attempts
5. **Safety**: a Candidate with a shorter log cannot steal votes from a node with a longer log
6. No node ever grants two votes in the same term

## Setup

```bash
bash courses/course-39-distributed-systems/challenges/02-raft-leader-election/setup.sh
cd ~/.kube-dojo-work/course-39/02-raft-leader-election
python3 -m venv .venv && . .venv/bin/activate && pip install pytest
.venv/bin/pytest tests/ -v
```

## Raft Election Rules (verbatim — this is the spec, not a hint)

### RequestVote RPC

Sent by: Candidate  
Arguments: `term`, `candidate_id`, `last_log_index`, `last_log_term`  
Reply: `term`, `vote_granted`

The receiver grants the vote if:
1. `term >= currentTerm`
2. `votedFor` is `None` or `candidate_id` (hasn't already voted for another candidate this term)
3. The candidate's log is at least as up-to-date as the receiver's log:
   - `last_log_term > receiver_last_log_term`, OR
   - `last_log_term == receiver_last_log_term` AND `last_log_index >= receiver_last_log_index`

If `term > currentTerm`: update `currentTerm = term`, revert to Follower, clear `votedFor`.

### Election Timer

- Each node has an election timeout randomized independently in `[150, 300]` ticks
- If no heartbeat received within timeout: start new election
- On receiving a valid heartbeat (AppendEntries from current leader): reset timer
- On becoming Leader: send heartbeats immediately

## Why the Log Up-to-Dateness Check Matters

```
Scenario (3 nodes, A B C):
  A is leader term=1. Commits entries 1-5.
  Network partition: A is isolated. B+C partition.
  B runs for term=2 leader. B has entries 1-5 → wins.
  B commits entry 6. Network heals.
  A re-joins. A has entries 1-5 only.

WITHOUT log check: A could win an election by getting C's vote:
  - C has entries 1-6 (B replicated 6 to C)
  - A proposes term=3, last_log_term=1, last_log_index=5
  - C's last_log_term=2, last_log_index=6
  - WITHOUT check: C grants vote → A becomes leader → overwrites entry 6 (committed!) → data loss

WITH log check: C sees A's last_log_term=1 < C's last_log_term=2 → refuses vote → A cannot win
```
