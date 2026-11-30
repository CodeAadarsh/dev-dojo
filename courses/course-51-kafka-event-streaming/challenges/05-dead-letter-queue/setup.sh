#!/usr/bin/env bash
set -euo pipefail

NAMESPACE="dojo-kafka"
BOOTSTRAP="kafka-0.kafka-headless.dojo-kafka.svc.cluster.local:9092"

echo "==> Setting up: Dead Letter Queue for Poison Messages"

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
  echo "  Waiting... retry $i/20"
  sleep 8
done

echo "==> Creating topics..."
kubectl exec kafka-client -n "$NAMESPACE" -- bash -c "
  kafka-topics.sh --bootstrap-server $BOOTSTRAP --create --topic payments-raw --partitions 3 --replication-factor 1 --if-not-exists
  kafka-topics.sh --bootstrap-server $BOOTSTRAP --create --topic payments-dlq --partitions 1 --replication-factor 1 --if-not-exists
  kafka-topics.sh --bootstrap-server $BOOTSTRAP --create --topic payments-processed --partitions 3 --replication-factor 1 --if-not-exists
"

echo "==> Producing 100 poison messages to payments-raw..."
kubectl exec kafka-client -n "$NAMESPACE" -- bash -c "
  for i in \$(seq 1 100); do
    echo 'POISON:{\"order_id\":\"ord-\$i\",\"corrupted\":true,\"garbage\":\"@@@###\$\$\$\"}'
  done | kafka-console-producer.sh \
    --bootstrap-server $BOOTSTRAP \
    --topic payments-raw
"

echo ""
echo "==> Setup complete."
echo ""
echo "    Topic payments-raw: 100 poison messages (all start with POISON:)"
echo "    Topic payments-dlq: empty"
echo "    Topic payments-processed: empty"
echo ""
echo "    Your task: consume from payments-raw, route POISON: messages to payments-dlq"
echo "    Consumer group to use: payments-processor"
echo ""
echo "    kubectl exec -it kafka-client -n dojo-kafka -- bash"
echo ""
