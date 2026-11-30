#!/usr/bin/env bash
set -euo pipefail

NAMESPACE="dojo-kafka"
BOOTSTRAP="kafka-0.kafka-headless.dojo-kafka.svc.cluster.local:9092"

echo "==> Setting up: Log Compaction Tombstone"

kubectl create namespace "$NAMESPACE" --dry-run=client -o yaml | kubectl apply -f -

# Ensure kafka-client pod
if ! kubectl get pod kafka-client -n "$NAMESPACE" &>/dev/null; then
  kubectl apply -f - << 'EOF'
apiVersion: v1
kind: Pod
metadata:
  name: kafka-client
  namespace: dojo-kafka
spec:
  containers:
  - name: client
    image: bitnami/kafka:3.7.0
    command: ["sleep", "86400"]
  restartPolicy: Always
EOF
  kubectl wait --for=condition=Ready pod/kafka-client -n "$NAMESPACE" --timeout=120s
fi

# Wait for Kafka
echo "==> Waiting for Kafka broker..."
for i in $(seq 1 20); do
  if kubectl exec kafka-client -n "$NAMESPACE" -- \
    kafka-broker-api-versions.sh --bootstrap-server "$BOOTSTRAP" &>/dev/null; then
    echo "Kafka ready."
    break
  fi
  sleep 8
done

# Create a compacted topic with aggressive compaction settings for the lab
echo "==> Creating compacted topic entity-state..."
kubectl exec kafka-client -n "$NAMESPACE" -- \
  kafka-topics.sh --bootstrap-server "$BOOTSTRAP" \
  --create --topic entity-state --partitions 1 --replication-factor 1 \
  --if-not-exists \
  --config "cleanup.policy=compact" \
  --config "min.cleanable.dirty.ratio=0.01" \
  --config "segment.ms=100" \
  --config "delete.retention.ms=100" \
  --config "min.compaction.lag.ms=0"

# Produce many records for various keys (old values, to be compacted away)
echo "==> Producing records with multiple updates per key..."
kubectl exec kafka-client -n "$NAMESPACE" -- bash -c "
  for i in \$(seq 1 50); do
    echo 'user-\$i=profile-v1'
  done | kafka-console-producer.sh \
    --bootstrap-server $BOOTSTRAP \
    --topic entity-state \
    --property parse.key=true \
    --property key.separator='='

  # Update user-1 through user-10 (old values should be compacted)
  for i in \$(seq 1 10); do
    echo 'user-\$i=profile-v2'
  done | kafka-console-producer.sh \
    --bootstrap-server $BOOTSTRAP \
    --topic entity-state \
    --property parse.key=true \
    --property key.separator='='

  # Produce tombstones for user-11 through user-20 (delete them)
  for i in \$(seq 11 20); do
    printf 'user-%s\t\n' \$i
  done | kafka-console-producer.sh \
    --bootstrap-server $BOOTSTRAP \
    --topic entity-state \
    --property parse.key=true \
    --property key.separator='	' \
    --property null.marker=__NULL__ 2>/dev/null || true

  # Hide the flag in the dojo-secret key
  echo 'dojo-secret=KUBE{compaction_tombstone_deleted_key_survives_epoch}' | \
  kafka-console-producer.sh \
    --bootstrap-server $BOOTSTRAP \
    --topic entity-state \
    --property parse.key=true \
    --property key.separator='='

  # Produce more records to push old segments to dirty state for compaction
  for i in \$(seq 51 200); do
    echo 'filler-key-\$i=filler-value-to-trigger-compaction'
  done | kafka-console-producer.sh \
    --bootstrap-server $BOOTSTRAP \
    --topic entity-state \
    --property parse.key=true \
    --property key.separator='='
"

# Wait briefly for compaction to run (aggressive settings)
echo "==> Waiting for log compaction to run..."
sleep 15

echo ""
echo "==> Setup complete."
echo ""
echo "    Topic 'entity-state': compacted topic with ~250 records"
echo "    After compaction: last value per key survives"
echo "    Key 'dojo-secret' has the flag in its value"
echo ""
echo "    Read the topic:"
echo "    kubectl exec -it kafka-client -n dojo-kafka -- \\"
echo "      kafka-console-consumer.sh \\"
echo "        --bootstrap-server $BOOTSTRAP \\"
echo "        --topic entity-state \\"
echo "        --from-beginning \\"
echo "        --property print.key=true \\"
echo "        --property key.separator='=' \\"
echo "        --timeout-ms 10000 2>/dev/null | grep 'dojo-secret'"
echo ""
