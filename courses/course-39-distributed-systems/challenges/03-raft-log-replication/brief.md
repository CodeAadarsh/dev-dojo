# Challenge 03 — Raft: Log Replication and Log Matching

You've got leader election working. Now the system needs to actually replicate data. This is where most Raft implementations have subtle bugs — the **Log Matching Property** is easy to state and surprisingly hard to implement correctly when leaders change and follower logs diverge.

The Log Matching Property: *if two nodes have the same (index, term) pair in their logs, every entry before that index is identical*.

Your task: implement `AppendEntries` with the full consistency check, so the test suite can verify that committed entries are never lost across leader changes.

## Mission

Build on `raft_node.py` from challenge 02. Implement:

1. `handle_append_entries_full(msg)` — full AppendEntries (with entries[], prevLogIndex, prevLogTerm, leaderCommit)
2. `replicate(command)` — Leader appends entry and sends AppendEntries to all peers
3. `handle_append_entries_response(msg)` — Leader processes follower responses, advances commitIndex

### What `verify.sh` checks

1. A single entry committed to leader is visible on all followers after propagation
2. A new leader does NOT overwrite committed entries (even if its own log is shorter initially)
3. `prevLogTerm` / `prevLogIndex` consistency check: a follower with diverged log rejects AppendEntries until leader backs up and repairs
4. `commitIndex` advances only after quorum acknowledgement
5. Stale leader (lower term) is rejected by followers
6. After 3 leader elections, committed entries from each term are present on all nodes

## Setup

```bash
bash courses/course-39-distributed-systems/challenges/03-raft-log-replication/setup.sh
cd ~/.kube-dojo-work/course-39/03-raft-log-replication
python3 -m venv .venv && . .venv/bin/activate && pip install pytest
.venv/bin/pytest tests/ -v
```

## AppendEntries RPC — Full Spec

Arguments: `term`, `leader_id`, `prev_log_index`, `prev_log_term`, `entries[]`, `leader_commit`

**Receiver implements**:

1. Reply false if `term < currentTerm`
2. Reply false if log doesn't contain an entry at `prev_log_index` with term `prev_log_term` (consistency check)
3. If an existing entry conflicts with a new one (same index, different term): delete the existing entry and all that follow it
4. Append any new entries not already in the log
5. If `leader_commit > commitIndex`: set `commitIndex = min(leader_commit, index of last new entry)`

**On reply**:

Leader receives `{success, match_index, term}`:
- If `term > currentTerm`: step down
- If `success`: update `nextIndex[follower] = match_index + 1`, `matchIndex[follower] = match_index`; check if any index N is committed (matchIndex[majority] >= N)
- If `!success`: decrement `nextIndex[follower]` by 1 and retry

## The Consistency Check in Detail

```
Leader log:    [t1:a, t1:b, t2:c, t2:d]
                 0     1     2     3    ← index

Follower log:  [t1:a, t1:b, t1:WRONG]  ← diverged at index 2

Leader sends AppendEntries:
  prevLogIndex=2, prevLogTerm=t2, entries=[t2:d]

Follower check:
  log[2].term = t1 ≠ t2 → REJECT (consistency check fails)

Leader: decrement nextIndex for this follower from 3 to 2
  sends: prevLogIndex=1, prevLogTerm=t1, entries=[t2:c, t2:d]

Follower check:
  log[1].term = t1 == t1 → ACCEPT
  log[2] conflicts: delete log[2] and beyond
  Append [t2:c, t2:d]
  Follower log is now: [t1:a, t1:b, t2:c, t2:d] ← matches leader
```

## Commit Safety

The leader may only commit an entry from the **current term** (never a previous term's entries directly). This prevents "phantom" commits:

```
Scenario where committing old-term entries directly is UNSAFE:
  Term 1: Leader A commits e1 on nodes A, B (not C, D, E — they were partitioned)
  Term 2: Leader B becomes leader. B has e1 (from A). B starts replicating.
  Term 2 ends: B commits new entry e2 on A, B, C.
  BUT: B never committed e1 on majority (only A, B). C, D, E don't have e1.
  New leader in term 3 on C, D, E won't have e1 either.
  
  If B had "committed" e1 as part of becoming leader, it would be incorrect.
  Raft's rule: only commit entries from the CURRENT term. e1 becomes "implicitly committed"
  when e2 (from term 2) is committed — because if e2 is at index N, and e1 is at index N-1,
  the Log Matching Property guarantees all nodes with e2 also have e1.
```
