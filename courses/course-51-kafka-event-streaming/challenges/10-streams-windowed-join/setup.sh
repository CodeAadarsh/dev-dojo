#!/usr/bin/env bash
set -euo pipefail

NAMESPACE="dojo-kafka"
BOOTSTRAP="kafka-0.kafka-headless.dojo-kafka.svc.cluster.local:9092"

echo "==> Setting up: Kafka Streams Windowed Join"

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

# Create topics
echo "==> Creating topics..."
kubectl exec kafka-client -n "$NAMESPACE" -- bash -c "
  kafka-topics.sh --bootstrap-server $BOOTSTRAP --create --topic orders --partitions 1 --replication-factor 1 --if-not-exists
  kafka-topics.sh --bootstrap-server $BOOTSTRAP --create --topic payments --partitions 1 --replication-factor 1 --if-not-exists
  kafka-topics.sh --bootstrap-server $BOOTSTRAP --create --topic order-payment-results --partitions 1 --replication-factor 1 --if-not-exists
"

# Produce order records (key=order_id, value=amount_paise)
echo "==> Producing order records..."
kubectl exec kafka-client -n "$NAMESPACE" -- bash -c "
  printf 'ord-1=1000\nord-2=2000\nord-3=3000\nord-4=4000\nord-5=5000\nord-6=6000\nord-7=7000\nord-8=8000\nord-9=9000\nord-10=10000\n' | \
  kafka-console-producer.sh \
    --bootstrap-server $BOOTSTRAP \
    --topic orders \
    --property parse.key=true \
    --property key.separator='='
"

# Produce payment records (key=order_id, value=payment_reference)
echo "==> Producing payment records..."
kubectl exec kafka-client -n "$NAMESPACE" -- bash -c "
  printf 'ord-1=PAY-aa1001\nord-2=PAY-bb2002\nord-3=PAY-cc3003\nord-4=PAY-dd4004\nord-5=PAY-ee5005\nord-6=PAY-ff6006\nord-7=PAY-gg7007\nord-8=PAY-hh8008\nord-9=PAY-ii9009\nord-10=PAY-jj0010\n' | \
  kafka-console-producer.sh \
    --bootstrap-server $BOOTSTRAP \
    --topic payments \
    --property parse.key=true \
    --property key.separator='='
"

echo ""
echo "==> Setup complete."
echo ""
echo "    Topic 'orders': 10 records (ord-1=1000 through ord-10=10000)"
echo "    Topic 'payments': 10 records (ord-1=PAY-aa1001 through ord-10=PAY-jj0010)"
echo "    Topic 'order-payment-results': empty"
echo ""
echo "    Your task: join orders + payments by key, write to order-payment-results"
echo "    Output format: key=order_id, value=amount|payment_ref"
echo "    Example: ord-1=1000|PAY-aa1001"
echo ""
echo "    kubectl exec -it kafka-client -n dojo-kafka -- bash"
echo ""
