# Solution: Gossip Convergence

## Complete Implementation

```python
import random, math
from dataclasses import dataclass, field
from typing import Dict, Set

ALIVE = "ALIVE"
SUSPECT = "SUSPECT"
DEAD = "DEAD"
SUSPECT_TIMEOUT = 3


@dataclass
class NodeInfo:
    state: str = ALIVE
    incarnation: int = 0
    suspect_since: int = -1


class GossipCluster:
    def __init__(self, n, fanout=3, seed=42):
        self.n = n
        self.fanout = fanout
        self.rng = random.Random(seed)
        self.current_round = 0
        self.view = {i: {j: NodeInfo() for j in range(n)} for i in range(n)}
        self.dead_nodes: Set[int] = set()

    def kill(self, node_id: int) -> None:
        self.dead_nodes.add(node_id)
        # Node's direct predecessor detects the failure
        detector = (node_id - 1) % self.n
        if detector not in self.dead_nodes:
            self.view[detector][node_id].state = SUSPECT
            self.view[detector][node_id].suspect_since = self.current_round

    def tick(self) -> None:
        self.current_round += 1
        live = [i for i in range(self.n) if i not in self.dead_nodes]
        for node_id in live:
            peers = [p for p in live if p != node_id]
            targets = self.rng.sample(peers, min(self.fanout, len(peers)))
            for target in targets:
                self._merge_views(node_id, target)

        # Apply suspect timeout
        for node_id in live:
            for other_id, info in self.view[node_id].items():
                if (info.state == SUSPECT and
                        info.suspect_since >= 0 and
                        self.current_round - info.suspect_since >= SUSPECT_TIMEOUT):
                    info.state = DEAD

    def _merge_views(self, src_id: int, dst_id: int) -> None:
        for node_k, src_info in self.view[src_id].items():
            dst_info = self.view[dst_id][node_k]
            # DEAD overrides everything (tombstone)
            if src_info.state == DEAD and dst_info.state != DEAD:
                dst_info.state = DEAD
                dst_info.incarnation = src_info.incarnation
                continue
            # Higher incarnation wins
            if src_info.incarnation > dst_info.incarnation:
                dst_info.state = src_info.state
                dst_info.incarnation = src_info.incarnation
                dst_info.suspect_since = src_info.suspect_since
            # Same incarnation: ALIVE > SUSPECT
            elif (src_info.incarnation == dst_info.incarnation and
                  src_info.state == ALIVE and dst_info.state == SUSPECT):
                dst_info.state = ALIVE
                dst_info.suspect_since = -1

    def state_of(self, node_id: int) -> str:
        live = [i for i in range(self.n) if i not in self.dead_nodes and i != node_id]
        if not live:
            return DEAD
        counts = {ALIVE: 0, SUSPECT: 0, DEAD: 0}
        for observer in live:
            counts[self.view[observer][node_id].state] += 1
        if counts[DEAD] > len(live) // 2:
            return DEAD
        if counts[SUSPECT] > len(live) // 2:
            return SUSPECT
        return ALIVE

    def knows_about_failure(self, failed_id: int) -> Set[int]:
        return {
            i for i in range(self.n)
            if i not in self.dead_nodes and i != failed_id and
            self.view[i][failed_id].state in (SUSPECT, DEAD)
        }

    def round_until_all_know(self, failed_id: int, max_rounds: int = 50) -> int:
        live = set(range(self.n)) - self.dead_nodes - {failed_id}
        rounds = 0
        while rounds < max_rounds:
            self.tick()
            rounds += 1
            if self.knows_about_failure(failed_id) >= live:
                return rounds
        raise AssertionError(f"Did not converge within {max_rounds} rounds")
```

## Production Pitfalls

1. **Gossip bandwidth scales with cluster state size**: each gossip message contains the full membership state (N entries). With 1000 nodes, each message is ~1000 entries. For large clusters, use delta gossip (only send state that changed since last gossip) or limit the gossip payload to a fixed size K of the most recently changed entries.

2. **Zombie nodes**: a node that crashed and was marked DEAD can be restarted with the same ID. It must start with an incarnation number higher than any DEAD record (read from disk or use a monotonic timestamp as incarnation).

3. **Network partition vs crash**: SWIM's indirect ping distinguishes "node crashed" from "path between A and B is partitioned." Without indirect ping, a partitioned node is falsely declared dead. This challenge simplifies to direct crash detection; production systems must implement the full indirect ping protocol.
