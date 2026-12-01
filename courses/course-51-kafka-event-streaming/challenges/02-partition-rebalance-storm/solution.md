# Solution: Partition Rebalance Storm

## Step 1: List ConfigMaps in the namespace

```bash
kubectl get configmaps -n dojo-kafka
```

Output includes:
- `kafka-cluster-config`
- `consumer-group-sla`
- `rebalance-incident-postmortem`  ← this one

## Step 2: Extract the flag

```bash
kubectl get configmap rebalance-incident-postmortem -n dojo-kafka \
  -o jsonpath='{.data.flag}'
```

Or via describe:

```bash
kubectl describe configmap rebalance-incident-postmortem -n dojo-kafka
```

The flag is in the `flag` key: `KUBE{cooperative_sticky_survives_rebalance_storm}`

## Why the Root Cause Is Correct

**Mixing assignors is the problem.** The `CooperativeStickyAssignor` uses the incremental cooperative rebalance protocol. When a new member joins or the group metadata changes, the protocol runs in two rounds: first revoke only what needs to move, then assign the freed partitions.

The `RangeAssignor` uses the classic eager protocol: **all** members revoke all partitions before anyone receives new assignments. If even one member in the group is on the eager protocol, the group coordinator falls back to the eager protocol for the entire group.

**The 412 rebalances in 8 minutes** happened because:
1. Pod-2 was restarted with the wrong assignor
2. Its heartbeat arrived with an eager protocol indication
3. The coordinator triggered a full rebalance
4. Pod-2's next heartbeat (after rejoining) again indicated eager protocol
5. Repeat, indefinitely

**The two-step migration path** (if you can't do an instant rollback):
1. All consumers add both assignors: `CooperativeStickyAssignor,RangeAssignor` (cooperative preferred)
2. Wait for one rebalance generation
3. All consumers remove `RangeAssignor`
4. Wait for one more rebalance
