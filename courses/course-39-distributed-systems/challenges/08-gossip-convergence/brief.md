# Challenge 08 — Gossip Convergence: SWIM-Style Failure Detection

A 32-node Consul cluster at your company started incorrectly marking healthy nodes as "suspect" during peak traffic. Investigation revealed the phi-accrual threshold was misconfigured for cross-AZ latency, causing premature suspicion. Meanwhile, the gossip convergence was taking 25+ seconds for 32 nodes — well above the 3-second SLA.

The root cause: gossip fanout was set to 1 (instead of 3), and the phi threshold was hard-coded to a low value. You're writing a simplified gossip simulator to verify that your fixes converge correctly.

## Mission

Implement `GossipCluster` in `gossip.py` so the verifier tests pass. The cluster must:
1. Propagate a "node failed" event to all live nodes within `ceil(log2(N)) + 2` rounds
2. Use push-pull gossip with fanout f=3
3. Correctly implement the SWIM suspect/confirm state machine

### What `verify.sh` checks

1. Fresh state propagates to all 16 live nodes within `ceil(log2(16)) + 2 = 6` rounds (fanout=3)
2. Node failure detected and propagated within convergence bound
3. A suspected node that "refutes" (is actually alive) transitions back to ALIVE before timeout
4. Dead nodes do not receive gossip messages
5. Incarnation numbers prevent old "Dead" messages from overriding "Alive" refutations

## Setup

```bash
bash courses/course-39-distributed-systems/challenges/08-gossip-convergence/setup.sh
cd ~/.kube-dojo-work/course-39/08-gossip-convergence
python3 -m venv .venv && . .venv/bin/activate && pip install pytest
.venv/bin/pytest tests/ -v
```

## State Machine

```
ALIVE → SUSPECT → DEAD
  ↑         │
  └─ refute ┘  (node sends alive message with higher incarnation)
```

## GossipCluster API

```python
cluster = GossipCluster(n=16, fanout=3, seed=42)
cluster.kill(node_id=5)       # simulate node crash
cluster.tick()                 # run one gossip round (all nodes gossip to f random peers)
cluster.state_of(node_id)     # returns "ALIVE" | "SUSPECT" | "DEAD"
cluster.knows_about_failure(killer_id=5)  # returns set of node_ids that know node 5 is dead/suspect
cluster.round_until_all_know(killed_id=5) # returns rounds taken for all live nodes to know
```
