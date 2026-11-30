# Partition Rebalance Storm

## Context

Your Kafka cluster experienced a rebalance storm: a consumer group with three members repeatedly cycled through rebalances because one consumer was mis-configured with the eager `RangeAssignor` while the others used `CooperativeStickyAssignor`. Mixing assignors triggers a full eager rebalance on every heartbeat from the incompatible member.

After the incident, an observability script annotated the event in a ConfigMap in the `dojo-kafka` namespace. The flag is embedded in that ConfigMap.

## Mission

1. Identify the ConfigMap in the `dojo-kafka` namespace that contains rebalance metadata.
2. Extract the flag from it.

## Extraction Paths

**Path 1 — kubectl describe:**
```bash
kubectl get configmaps -n dojo-kafka
kubectl describe configmap <name> -n dojo-kafka
```

**Path 2 — kubectl -o jsonpath:**
```bash
kubectl get configmap <name> -n dojo-kafka \
  -o jsonpath='{.data}'
```

**Path 3 — kubectl -o yaml:**
```bash
kubectl get configmap <name> -n dojo-kafka -o yaml
```

## Why This Matters

Rebalance storms destroy consumer throughput. When a consumer group rebalances, all consumption stops until the new assignment is distributed. Mixing `RangeAssignor` (eager) and `CooperativeStickyAssignor` (incremental) in the same group forces a full eager rebalance — every consumer stops, all partitions are revoked, then reassigned from scratch.

The fix is straightforward: all consumers in a group must use the same assignor. Rolling migration from eager to cooperative requires a two-step upgrade using the `CooperativeStickyAssignor`'s compatibility mode: in the first generation, old members keep `RangeAssignor` while new members add both assignors in preference order. The group coordinator picks the intersection (eager for that generation). In the second generation, all members have switched to cooperative-only.
