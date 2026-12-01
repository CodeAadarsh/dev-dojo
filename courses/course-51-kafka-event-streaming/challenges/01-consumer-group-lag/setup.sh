#!/usr/bin/env bash
set -euo pipefail

NAMESPACE="dojo-kafka"

echo "==> Setting up: Consumer Group Lag to Zero"

kubectl create namespace "$NAMESPACE" --dry-run=client -o yaml | kubectl apply -f -

# Zookeeper for Kafka coordination
kubectl apply -f - << 'EOF'
apiVersion: apps/v1
kind: StatefulSet
metadata:
  name: zookeeper
  namespace: dojo-kafka
spec:
  serviceName: zookeeper-headless
  replicas: 1
  selector:
    matchLabels:
      app: zookeeper
  template:
    metadata:
      labels:
        app: zookeeper
    spec:
      containers:
      - name: zookeeper
        image: bitnami/zookeeper:3.8.4
        ports:
        - containerPort: 2181
        env:
        - name: ALLOW_ANONYMOUS_LOGIN
          value: "yes"
        - name: ZOO_LOG_LEVEL
          value: "WARN"
EOF

kubectl apply -f - << 'EOF'
apiVersion: v1
kind: Service
metadata:
  name: zookeeper-headless
  namespace: dojo-kafka
spec:
  clusterIP: None
  selector:
    app: zookeeper
  ports:
  - port: 2181
    name: client
EOF

# Kafka StatefulSet
kubectl apply -f - << 'EOF'
apiVersion: apps/v1
kind: StatefulSet
metadata:
  name: kafka
  namespace: dojo-kafka
spec:
  serviceName: kafka-headless
  replicas: 3
  selector:
    matchLabels:
      app: kafka
  template:
    metadata:
      labels:
        app: kafka
    spec:
      initContainers:
      - name: wait-for-zk
        image: busybox:1.36.1
        command: ['sh', '-c', 'until nc -z zookeeper-headless 2181; do echo waiting; sleep 2; done']
      containers:
      - name: kafka
        image: bitnami/kafka:3.7.0
        ports:
        - containerPort: 9092
          name: kafka
        env:
        - name: KAFKA_CFG_ZOOKEEPER_CONNECT
          value: "zookeeper-headless:2181"
        - name: KAFKA_CFG_LISTENERS
          value: "PLAINTEXT://:9092"
        - name: KAFKA_CFG_ADVERTISED_LISTENERS
          value: "PLAINTEXT://$(POD_NAME).kafka-headless.dojo-kafka.svc.cluster.local:9092"
        - name: POD_NAME
          valueFrom:
            fieldRef:
              fieldPath: metadata.name
        - name: KAFKA_CFG_AUTO_CREATE_TOPICS_ENABLE
          value: "true"
        - name: KAFKA_CFG_LOG_RETENTION_HOURS
          value: "168"
        - name: ALLOW_PLAINTEXT_LISTENER
          value: "yes"
        - name: KAFKA_CFG_LOG_LEVEL
          value: "WARN"
EOF

kubectl apply -f - << 'EOF'
apiVersion: v1
kind: Service
metadata:
  name: kafka-headless
  namespace: dojo-kafka
spec:
  clusterIP: None
  selector:
    app: kafka
  ports:
  - port: 9092
    name: kafka
EOF

# Client pod with Kafka tools
kubectl apply -f - << 'EOF'
apiVersion: v1
kind: Pod
metadata:
  name: kafka-client
  namespace: dojo-kafka
  labels:
    app: kafka-client
spec:
  containers:
  - name: client
    image: bitnami/kafka:3.7.0
    command: ["sleep", "86400"]
  restartPolicy: Always
EOF

echo "==> Waiting for Kafka brokers to be ready..."
kubectl rollout status statefulset/zookeeper -n "$NAMESPACE" --timeout=120s
kubectl rollout status statefulset/kafka -n "$NAMESPACE" --timeout=180s
kubectl wait --for=condition=Ready pod/kafka-client -n "$NAMESPACE" --timeout=120s

echo "==> Creating topic dojo-events (6 partitions)..."
# Retry until at least one broker is accepting connections
for i in $(seq 1 15); do
  if kubectl exec kafka-client -n "$NAMESPACE" -- \
    kafka-topics.sh \
      --bootstrap-server kafka-0.kafka-headless.dojo-kafka.svc.cluster.local:9092 \
      --create \
      --topic dojo-events \
      --partitions 6 \
      --replication-factor 1 \
      --if-not-exists 2>/dev/null; then
    echo "Topic created."
    break
  fi
  echo "  Broker not ready yet, retry $i/15..."
  sleep 10
done

echo "==> Producing 1000 messages to dojo-events..."
kubectl exec kafka-client -n "$NAMESPACE" -- bash -c '
  for i in $(seq 1 1000); do
    echo "event-$i:payload-$(date +%s%N)"
  done | kafka-console-producer.sh \
    --bootstrap-server kafka-0.kafka-headless.dojo-kafka.svc.cluster.local:9092 \
    --topic dojo-events \
    --property "parse.key=true" \
    --property "key.separator=:"
'

echo ""
echo "==> Setup complete."
echo ""
echo "    1000 messages in topic 'dojo-events' (6 partitions)"
echo "    Consumer group 'dojo-analytics' has NOT consumed yet — lag = 1000"
echo ""
echo "    Your task: consume all messages with group 'dojo-analytics', verify lag = 0"
echo ""
echo "    Get a shell: kubectl exec -it kafka-client -n dojo-kafka -- bash"
echo "    Bootstrap:   kafka-0.kafka-headless.dojo-kafka.svc.cluster.local:9092"
echo ""
