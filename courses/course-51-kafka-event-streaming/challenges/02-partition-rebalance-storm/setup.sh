#!/usr/bin/env bash
set -euo pipefail

NAMESPACE="dojo-kafka"

echo "==> Setting up: Partition Rebalance Storm"

kubectl create namespace "$NAMESPACE" --dry-run=client -o yaml | kubectl apply -f -

# Simulate the rebalance storm post-mortem metadata
kubectl apply -f - << 'EOF'
apiVersion: v1
kind: ConfigMap
metadata:
  name: rebalance-incident-postmortem
  namespace: dojo-kafka
  labels:
    dojo.challenge: "02-partition-rebalance-storm"
    dojo.type: "incident-metadata"
  annotations:
    dojo.incident/id: "INC-2026-1130-kafka-rebalance"
    dojo.incident/severity: "P2"
    dojo.incident/resolved: "true"
data:
  incident_id: "INC-2026-1130-kafka-rebalance"
  group_id: "payment-processors"
  root_cause: |
    Consumer payment-processor-pod-2 was deployed with partition.assignment.strategy=RangeAssignor.
    The other two consumers (payment-processor-pod-0 and payment-processor-pod-1) used
    CooperativeStickyAssignor. Mixing eager and incremental assignors in the same group forces a
    full eager rebalance on every heartbeat from the incompatible member. The group rebalanced
    412 times in 8 minutes, causing 100% processing downtime for the payment pipeline.
  impact: |
    - Payment processing lag peaked at 94,000 messages
    - 8 minutes of complete processing downtime
    - Downstream alert: payment confirmation delays > 5 minutes
  resolution: |
    Rolled back payment-processor-pod-2 to CooperativeStickyAssignor.
    All consumers now use the same assignor. Rebalances resolved.
  rebalance_count: "412"
  downtime_minutes: "8"
  flag: "KUBE{cooperative_sticky_survives_rebalance_storm}"
  recommendation: |
    Enforce assignor configuration via a Kafka Admission Webhook or add
    partition.assignment.strategy to the standard producer config template.
    Never mix eager and incremental assignors in the same consumer group.
EOF

# Also create a few distractor ConfigMaps to make it slightly more interesting
kubectl apply -f - << 'EOF'
apiVersion: v1
kind: ConfigMap
metadata:
  name: kafka-cluster-config
  namespace: dojo-kafka
data:
  bootstrap_servers: "kafka-headless:9092"
  default_replication_factor: "3"
  min_insync_replicas: "2"
EOF

kubectl apply -f - << 'EOF'
apiVersion: v1
kind: ConfigMap
metadata:
  name: consumer-group-sla
  namespace: dojo-kafka
data:
  max_acceptable_lag_messages: "10000"
  alert_threshold_minutes: "5"
  group_ids: "payment-processors,analytics-workers,notification-fanout"
EOF

echo ""
echo "==> Setup complete."
echo ""
echo "    A rebalance storm incident has been documented in the dojo-kafka namespace."
echo "    The flag is hidden in a ConfigMap that records the post-mortem."
echo ""
echo "    Start here: kubectl get configmaps -n dojo-kafka"
echo ""
