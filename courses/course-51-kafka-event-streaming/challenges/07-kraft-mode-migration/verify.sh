#!/usr/bin/env bash
set -uo pipefail

NAMESPACE="dojo-kafka"
KRAFT_BOOTSTRAP="kafka-kraft-0.kafka-kraft-headless.dojo-kafka.svc.cluster.local:9092"

fail() { echo "FAIL: $1" >&2; exit 1; }

echo "==> Verifying: KRaft Mode"

# Check kafka-kraft pod is running
kubectl get pod kafka-kraft-0 -n "$NAMESPACE" &>/dev/null \
  || fail "Pod kafka-kraft-0 not found. Run setup.sh first."

POD_STATUS=$(kubectl get pod kafka-kraft-0 -n "$NAMESPACE" \
  -o jsonpath='{.status.phase}')
[ "$POD_STATUS" = "Running" ] \
  || fail "Pod kafka-kraft-0 is not Running (status: $POD_STATUS)."

# Check KRaft broker accepts connections
kubectl exec kafka-client -n "$NAMESPACE" -- \
  kafka-broker-api-versions.sh --bootstrap-server "$KRAFT_BOOTSTRAP" &>/dev/null \
  || fail "KRaft broker is not accepting connections at $KRAFT_BOOTSTRAP."

# Check meta.properties exists and contains the cluster ID
META=$(kubectl exec kafka-kraft-0 -n "$NAMESPACE" -- \
  cat /bitnami/kafka/data/meta.properties 2>/dev/null) \
  || fail "meta.properties not found in /bitnami/kafka/data/. KRaft storage not formatted."

echo "meta.properties:"
echo "$META"

echo "$META" | grep -q "xtzWWN18Riy_jxNksDOEoA" \
  || fail "Cluster ID in meta.properties does not match expected value xtzWWN18Riy_jxNksDOEoA."

echo "$META" | grep -q "version=" \
  || fail "meta.properties is missing 'version=' line. Storage may not be properly formatted."

# Verify topic kraft-migration-test exists and has 10 records
TOPIC_LIST=$(kubectl exec kafka-client -n "$NAMESPACE" -- \
  kafka-topics.sh --bootstrap-server "$KRAFT_BOOTSTRAP" --list 2>/dev/null)

echo "$TOPIC_LIST" | grep -q "kraft-migration-test" \
  || fail "Topic 'kraft-migration-test' not found on KRaft broker. The KRaft node should have this topic."

OFFSET=$(kubectl exec kafka-client -n "$NAMESPACE" -- \
  kafka-run-class.sh kafka.tools.GetOffsetShell \
    --bootstrap-server "$KRAFT_BOOTSTRAP" \
    --topic kraft-migration-test \
    --time -1 2>/dev/null | awk -F: '{sum += $3} END {print sum+0}')

[ "$OFFSET" -ge 10 ] \
  || fail "Topic kraft-migration-test has $OFFSET messages, expected at least 10."

# Check metadata quorum status
QUORUM_STATUS=$(kubectl exec kafka-client -n "$NAMESPACE" -- \
  kafka-metadata-quorum.sh \
    --bootstrap-server "$KRAFT_BOOTSTRAP" \
    describe --status 2>/dev/null) || true

echo ""
echo "Quorum status:"
echo "$QUORUM_STATUS"

echo ""
echo "==> KRaft mode verified."
echo "    Cluster ID: xtzWWN18Riy_jxNksDOEoA"
echo "    Topic kraft-migration-test: $OFFSET records accessible"
echo "    ZooKeeper: not required"
echo ""
echo 'KUBE{kraft_quorum_active_zookeeper_gone_forever}'
