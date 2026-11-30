#!/usr/bin/env bash
set -euo pipefail

NAMESPACE="dojo-kafka"
BOOTSTRAP="kafka-0.kafka-headless.dojo-kafka.svc.cluster.local:9092"

echo "==> Setting up: KRaft Mode Migration"

kubectl create namespace "$NAMESPACE" --dry-run=client -o yaml | kubectl apply -f -

# Generate a stable cluster ID for KRaft
CLUSTER_ID="xtzWWN18Riy_jxNksDOEoA"

# Store cluster ID in a ConfigMap
kubectl apply -f - << EOF
apiVersion: v1
kind: ConfigMap
metadata:
  name: kraft-cluster-config
  namespace: dojo-kafka
  labels:
    dojo.challenge: "07-kraft-mode-migration"
data:
  cluster_id: "$CLUSTER_ID"
  node_id: "1"
  note: "Use this cluster ID when formatting KRaft storage with kafka-storage.sh format"
EOF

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

# Deploy KRaft-combined node (controller + broker)
kubectl apply -f - << EOF
apiVersion: v1
kind: ConfigMap
metadata:
  name: kafka-kraft-config
  namespace: dojo-kafka
data:
  server.properties: |
    process.roles=broker,controller
    node.id=1
    controller.quorum.voters=1@kafka-kraft-0.kafka-kraft-headless.dojo-kafka.svc.cluster.local:9093
    listeners=PLAINTEXT://:9092,CONTROLLER://:9093
    inter.broker.listener.name=PLAINTEXT
    advertised.listeners=PLAINTEXT://kafka-kraft-0.kafka-kraft-headless.dojo-kafka.svc.cluster.local:9092
    controller.listener.names=CONTROLLER
    log.dirs=/bitnami/kafka/data
    num.partitions=1
    offsets.topic.replication.factor=1
    transaction.state.log.replication.factor=1
    transaction.state.log.min.isr=1
    log.retention.hours=168
    log.segment.bytes=1073741824
    log.retention.check.interval.ms=300000
    auto.create.topics.enable=true
EOF

kubectl apply -f - << 'EOF'
apiVersion: apps/v1
kind: StatefulSet
metadata:
  name: kafka-kraft
  namespace: dojo-kafka
  labels:
    app: kafka-kraft
spec:
  serviceName: kafka-kraft-headless
  replicas: 1
  selector:
    matchLabels:
      app: kafka-kraft
  template:
    metadata:
      labels:
        app: kafka-kraft
    spec:
      initContainers:
      - name: format-storage
        image: bitnami/kafka:3.7.0
        command:
          - /bin/bash
          - -c
          - |
            mkdir -p /bitnami/kafka/data
            if [ ! -f /bitnami/kafka/data/meta.properties ]; then
              kafka-storage.sh format \
                --config /config/server.properties \
                --cluster-id xtzWWN18Riy_jxNksDOEoA \
                --ignore-formatted
              echo "Storage formatted."
            else
              echo "Storage already formatted."
            fi
        volumeMounts:
        - name: data
          mountPath: /bitnami/kafka/data
        - name: config
          mountPath: /config
      containers:
      - name: kafka
        image: bitnami/kafka:3.7.0
        command:
          - /bin/bash
          - -c
          - |
            exec kafka-server-start.sh /config/server.properties
        ports:
        - containerPort: 9092
          name: kafka
        - containerPort: 9093
          name: controller
        env:
        - name: KAFKA_CFG_LOG_LEVEL
          value: "WARN"
        volumeMounts:
        - name: data
          mountPath: /bitnami/kafka/data
        - name: config
          mountPath: /config
      volumes:
      - name: config
        configMap:
          name: kafka-kraft-config
  volumeClaimTemplates:
  - metadata:
      name: data
    spec:
      accessModes: ["ReadWriteOnce"]
      resources:
        requests:
          storage: 1Gi
EOF

kubectl apply -f - << 'EOF'
apiVersion: v1
kind: Service
metadata:
  name: kafka-kraft-headless
  namespace: dojo-kafka
spec:
  clusterIP: None
  selector:
    app: kafka-kraft
  ports:
  - port: 9092
    name: kafka
  - port: 9093
    name: controller
EOF

echo "==> Waiting for KRaft broker to be ready..."
kubectl rollout status statefulset/kafka-kraft -n "$NAMESPACE" --timeout=180s

echo "==> Waiting for KRaft broker to accept connections..."
KRAFT_BOOTSTRAP="kafka-kraft-0.kafka-kraft-headless.dojo-kafka.svc.cluster.local:9092"
for i in $(seq 1 20); do
  if kubectl exec kafka-client -n "$NAMESPACE" -- \
    kafka-broker-api-versions.sh --bootstrap-server "$KRAFT_BOOTSTRAP" &>/dev/null; then
    echo "KRaft broker ready."
    break
  fi
  echo "  Waiting... retry $i/20"
  sleep 10
done

# Create topic and produce messages
kubectl exec kafka-client -n "$NAMESPACE" -- \
  kafka-topics.sh --bootstrap-server "$KRAFT_BOOTSTRAP" \
  --create --topic kraft-migration-test --partitions 1 --replication-factor 1 --if-not-exists

kubectl exec kafka-client -n "$NAMESPACE" -- bash -c "
  for i in \$(seq 1 10); do echo \"kraft-record-\$i\"; done | \
  kafka-console-producer.sh --bootstrap-server $KRAFT_BOOTSTRAP --topic kraft-migration-test
"

echo ""
echo "==> Setup complete."
echo ""
echo "    KRaft-combined node: kafka-kraft-0 (controller + broker)"
echo "    Bootstrap: kafka-kraft-0.kafka-kraft-headless.dojo-kafka.svc.cluster.local:9092"
echo "    Cluster ID: xtzWWN18Riy_jxNksDOEoA (in ConfigMap kraft-cluster-config)"
echo "    Topic: kraft-migration-test (10 records)"
echo ""
echo "    Verify quorum:"
echo "    kubectl exec -it kafka-client -n dojo-kafka -- kafka-metadata-quorum.sh \\"
echo "      --bootstrap-server kafka-kraft-0.kafka-kraft-headless.dojo-kafka.svc.cluster.local:9092 \\"
echo "      describe --status"
echo ""
