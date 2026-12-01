# ZooKeeper to KRaft Migration

## Context

Your team runs Kafka 3.7 in ZooKeeper mode. ZooKeeper mode is deprecated in 3.7 and will be removed in Kafka 4.0. The migration to KRaft (Kafka Raft Metadata) must happen before the upgrade to 4.0.

This challenge simulates the KRaft migration process within a Kubernetes environment using the official migration path:
1. Deploy KRaft controller nodes alongside existing ZooKeeper-mode brokers.
2. Run migration mode: brokers operate with KRaft controllers but ZooKeeper as a backup.
3. Finalize migration: cut over to KRaft-only mode, decommission ZooKeeper.

For this challenge, the migration has been partially set up. Your task is to complete the KRaft initialization, verify the quorum is active, and confirm the metadata.version indicates KRaft mode.

## Environment

After `setup.sh`:
- Namespace: `dojo-kafka`
- ZooKeeper cluster: `zookeeper` StatefulSet (1 replica)
- Kafka brokers (ZK mode): `kafka` StatefulSet (1 broker for simplicity)
- KRaft controller ConfigMap: pre-generated with cluster ID
- Topic `kraft-migration-test`: 1 partition with 10 messages
- Client pod: `kafka-client`

## Mission

1. Format the KRaft metadata directory on a new KRaft-combined node.
2. Deploy a KRaft-combined broker using the pre-generated cluster ID.
3. Verify the KRaft quorum is active using `kafka-metadata-quorum.sh`.
4. Confirm the new broker can list the `kraft-migration-test` topic.
5. Run `verify.sh`.

## KRaft Storage Formatting

```bash
# Generate a cluster ID (or use the one from the ConfigMap)
CLUSTER_ID=$(kubectl get configmap kraft-cluster-config -n dojo-kafka \
  -o jsonpath='{.data.cluster_id}')

# Format storage on the KRaft node
kubectl exec kafka-kraft-0 -n dojo-kafka -- \
  kafka-storage.sh format \
    --config /opt/bitnami/kafka/config/kraft/server.properties \
    --cluster-id $CLUSTER_ID
```

## Verifying KRaft Quorum

```bash
kubectl exec kafka-client -n dojo-kafka -- \
  kafka-metadata-quorum.sh \
    --bootstrap-server kafka-kraft-0.kafka-kraft-headless.dojo-kafka.svc.cluster.local:9092 \
    describe --status
```
