# Solution: CAP / PACELC Classifications

## System Classifications

**ShopCart DB**: PA/EL (AP, eventually consistent)
- W=1 means writes succeed on one node with no quorum — AP during partition
- Returns immediately (no quorum wait) — EL (latency-favoring) in normal ops

**LockService**: PC/EC (CP, strongly consistent)
- Refuses writes when quorum is unreachable — CP during partition
- Waits for majority ACK in normal ops — EC (consistency-favoring)

**MetricsStore**: PA/EL (AP, eventually consistent)
- Primary continues accepting writes during partition — AP
- Writes acknowledged before replication — EL (lowest latency)

## Why These Distinctions Matter in Practice

A PA/EL system (DynamoDB, Cassandra default) is excellent for high-throughput workloads where occasional stale reads are acceptable (shopping carts, session tokens, metrics). It fails for financial data, distributed locks, and anything where the application cannot tolerate seeing stale state.

A PC/EC system (etcd, ZooKeeper, Spanner) adds latency to every write (1-2ms intra-datacenter, 10-200ms globally). This is the right choice when correctness matters more than raw throughput.

## The Deep Pitfall

PACELC reveals that some systems claim to be "configurable" on both axes:
- Cassandra with `QUORUM` reads/writes is PA/EC in practice (you chose consistency in normal ops)
- Cassandra with `ONE` reads/writes is PA/EL

The misconfiguration trap: a team that sets `QUORUM` for writes and `ONE` for reads thinks they're consistent. They are not: W=QUORUM=3, R=ONE=1, N=5 → W+R=4 ≤ 5 → NOT consistent. They need W+R>N.
