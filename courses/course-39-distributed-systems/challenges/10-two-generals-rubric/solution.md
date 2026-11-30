# Solution: Two Generals Rubric

The Two Generals problem applies to: (1) irreversible actions, (2) where both parties must commit simultaneously, (3) over an unreliable channel with no guaranteed delivery.

Most real problems escape it by: making actions reversible/idempotent, using a durable coordinator, accepting "best effort with compensation", or running transactions on a single node.

Scenarios 2 and 5 are fundamentally impossible (without probabilistic relaxation).
Scenarios 1, 3, 4 are solvable with 2PC/Saga/ACID respectively.
