# Challenge 06 — Hybrid Logical Clock: Causality Under Drift

Your distributed database is deployed across two datacenters. The clocks in DC-West are running 500ms fast relative to DC-East (a known NTP misconfiguration that's being fixed). Meanwhile, users are generating writes.

A vector clock would handle this correctly but costs O(N) space per message. Physical timestamps are wrong (they'll misorient the happens-before relation due to drift). You need a Hybrid Logical Clock that:
1. Preserves causality (if A sent a message to B, B's HLC is always after A's HLC)
2. Stays close to physical time (the `l` component never drifts beyond 500ms from real time)
3. Uses only O(1) space per message (a 2-tuple, not a vector)

## Mission

Implement the `HLC` class in `hlc.py`. The verifier runs tests with deliberate 500ms clock drift between nodes.

### What `verify.sh` checks

1. HLC always advances: `hlc.send()` returns a timestamp strictly greater than all previous timestamps
2. Causality preserved: if `A.send()` → `B.receive(msg)`, then `B.now() > A.now()` before send
3. Clock drift handling: when receiving a message from a node with 500ms ahead clock, the receiver's `l` advances but `c` resets (not unbounded growth)
4. Monotonicity: `HLC.send()` is always greater than `HLC.recv()` for the same node
5. Comparison: `hlc_a < hlc_b` iff (l_a, c_a) < (l_b, c_b) lexicographically

## Setup

```bash
bash courses/course-39-distributed-systems/challenges/06-hlc-causality/setup.sh
cd ~/.kube-dojo-work/course-39/06-hlc-causality
python3 -m venv .venv && . .venv/bin/activate && pip install pytest
.venv/bin/pytest tests/ -v
```

## HLC Algorithm

```
State per node: (l, c) where l = max physical time seen, c = logical counter

send() or local_event():
  l_new = max(l, pt())
  if l_new == l:
    c = c + 1
  else:
    c = 0
  l = l_new
  return (l, c)

recv(l_msg, c_msg):
  l_new = max(l, l_msg, pt())
  if l_new == l == l_msg:
    c = max(c, c_msg) + 1
  elif l_new == l:
    c = c + 1
  elif l_new == l_msg:
    c = c_msg + 1
  else:
    c = 0
  l = l_new
  return (l, c)
```

## Comparison

HLC timestamps are compared lexicographically: `(l1, c1) < (l2, c2)` iff `l1 < l2` or (`l1 == l2` and `c1 < c2`).

This correctly captures causality: if `e happened-before f`, then `hlc(e) < hlc(f)`.
