#!/usr/bin/env bash
set -euo pipefail

NAMESPACE="dojo-kafka"
BOOTSTRAP="kafka-0.kafka-headless.dojo-kafka.svc.cluster.local:9092"

echo "==> Setting up: Exactly-Once Aggregation"

kubectl create namespace "$NAMESPACE" --dry-run=client -o yaml | kubectl apply -f -

# Ensure kafka is up (re-use from challenge-01 if present, otherwise create minimal)
if ! kubectl get statefulset kafka -n "$NAMESPACE" &>/dev/null; then
  echo "Deploying Kafka..."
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
        command: ['sh', '-c', 'until nc -z zookeeper-headless 2181; do sleep 2; done']
      containers:
      - name: kafka
        image: bitnami/kafka:3.7.0
        ports:
        - containerPort: 9092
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
  kubectl rollout status statefulset/zookeeper -n "$NAMESPACE" --timeout=120s
  kubectl rollout status statefulset/kafka -n "$NAMESPACE" --timeout=180s
  kubectl wait --for=condition=Ready pod/kafka-client -n "$NAMESPACE" --timeout=120s
fi

echo "==> Creating topics eos-input and eos-counts..."
for i in $(seq 1 15); do
  if kubectl exec kafka-client -n "$NAMESPACE" -- bash -c "
    kafka-topics.sh --bootstrap-server $BOOTSTRAP --create --topic eos-input --partitions 3 --replication-factor 1 --if-not-exists &&
    kafka-topics.sh --bootstrap-server $BOOTSTRAP --create --topic eos-counts --partitions 3 --replication-factor 1 --if-not-exists
  " 2>/dev/null; then
    echo "Topics created."
    break
  fi
  echo "  Waiting for broker... retry $i/15"
  sleep 8
done

echo "==> Producing 300 events (100 per user: alice, bob, charlie)..."
kubectl exec kafka-client -n "$NAMESPACE" -- bash -c "
  for i in \$(seq 1 100); do
    echo 'alice:event-\$i'
    echo 'bob:event-\$i'
    echo 'charlie:event-\$i'
  done | kafka-console-producer.sh \
    --bootstrap-server $BOOTSTRAP \
    --topic eos-input \
    --property 'parse.key=true' \
    --property 'key.separator=:'
"

# Create the Streams app properties ConfigMap
kubectl apply -f - << 'EOF'
apiVersion: v1
kind: ConfigMap
metadata:
  name: eos-streams-app
  namespace: dojo-kafka
  labels:
    dojo.challenge: "03-exactly-once-aggregation"
data:
  streams.properties: |
    application.id=eos-word-count
    bootstrap.servers=kafka-0.kafka-headless.dojo-kafka.svc.cluster.local:9092
    processing.guarantee=exactly_once_v2
    input.topic=eos-input
    output.topic=eos-counts
    default.key.serde=org.apache.kafka.common.serialization.Serdes$StringSerde
    default.value.serde=org.apache.kafka.common.serialization.Serdes$StringSerde
    commit.interval.ms=100
    cache.max.bytes.buffering=0
  README: |
    This ConfigMap holds the Kafka Streams application configuration.

    Deploy a Job that:
    1. Reads /config/streams.properties
    2. Runs a KStream groupByKey().count() topology
    3. Writes count output to eos-counts topic (key=user_id, value=count as string)

    The processing.guarantee=exactly_once_v2 setting is critical.
    Without it, restarts will cause duplicate counts.

    You can implement the topology inline in a bash script using the kafka-streams
    command-line tools, or write a minimal Java Streams app.

    Simplest approach: use a pre-built Kafka Streams wordcount example app
    available in the bitnami/kafka image at:
      /opt/bitnami/kafka/bin/kafka-run-class.sh kafka.tools.StreamsResetter

    For a pure bash approach, consume from eos-input, aggregate with awk,
    and produce the aggregated counts to eos-counts.
EOF

echo ""
echo "==> Setup complete."
echo ""
echo "    Input topic: eos-input (300 events: 100 each for alice, bob, charlie)"
echo "    Output topic: eos-counts (write your aggregated counts here)"
echo "    App config: ConfigMap 'eos-streams-app' in dojo-kafka namespace"
echo ""
echo "    Your task: consume eos-input, count per key, write to eos-counts"
echo "    Expected: alice→100, bob→100, charlie→100"
echo ""
echo "    See: kubectl get configmap eos-streams-app -n dojo-kafka -o yaml"
echo ""
