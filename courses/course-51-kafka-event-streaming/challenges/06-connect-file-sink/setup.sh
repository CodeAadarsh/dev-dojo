#!/usr/bin/env bash
set -euo pipefail

NAMESPACE="dojo-kafka"
BOOTSTRAP="kafka-0.kafka-headless.dojo-kafka.svc.cluster.local:9092"

echo "==> Setting up: Kafka Connect FileStreamSinkConnector"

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

# Create sink-test topic
kubectl exec kafka-client -n "$NAMESPACE" -- \
  kafka-topics.sh --bootstrap-server "$BOOTSTRAP" \
  --create --topic sink-test --partitions 1 --replication-factor 1 --if-not-exists

# Produce 20 records
kubectl exec kafka-client -n "$NAMESPACE" -- bash -c "
  for i in \$(seq 1 20); do echo \"record-\$i\"; done | \
  kafka-console-producer.sh --bootstrap-server $BOOTSTRAP --topic sink-test
"

# Deploy Kafka Connect (standalone mode using bitnami/kafka image)
kubectl apply -f - << 'EOF'
apiVersion: v1
kind: ConfigMap
metadata:
  name: kafka-connect-config
  namespace: dojo-kafka
data:
  connect-distributed.properties: |
    bootstrap.servers=kafka-0.kafka-headless.dojo-kafka.svc.cluster.local:9092
    group.id=connect-cluster
    key.converter=org.apache.kafka.connect.storage.StringConverter
    value.converter=org.apache.kafka.connect.storage.StringConverter
    key.converter.schemas.enable=false
    value.converter.schemas.enable=false
    offset.storage.topic=connect-offsets
    offset.storage.replication.factor=1
    config.storage.topic=connect-configs
    config.storage.replication.factor=1
    status.storage.topic=connect-status
    status.storage.replication.factor=1
    offset.flush.interval.ms=10000
    rest.host.name=0.0.0.0
    rest.port=8083
    plugin.path=/opt/bitnami/kafka/plugins,/usr/share/java
EOF

kubectl apply -f - << 'EOF'
apiVersion: apps/v1
kind: Deployment
metadata:
  name: kafka-connect
  namespace: dojo-kafka
  labels:
    app: kafka-connect
spec:
  replicas: 1
  selector:
    matchLabels:
      app: kafka-connect
  template:
    metadata:
      labels:
        app: kafka-connect
    spec:
      containers:
      - name: connect
        image: bitnami/kafka:3.7.0
        command:
          - /bin/bash
          - -c
          - |
            mkdir -p /tmp/connect
            exec connect-distributed.sh /config/connect-distributed.properties
        ports:
        - containerPort: 8083
        volumeMounts:
        - name: config
          mountPath: /config
      volumes:
      - name: config
        configMap:
          name: kafka-connect-config
EOF

kubectl apply -f - << 'EOF'
apiVersion: v1
kind: Service
metadata:
  name: kafka-connect-svc
  namespace: dojo-kafka
spec:
  selector:
    app: kafka-connect
  ports:
  - port: 8083
    targetPort: 8083
EOF

echo "==> Waiting for Kafka Connect to be ready..."
kubectl rollout status deployment/kafka-connect -n "$NAMESPACE" --timeout=180s

echo "==> Waiting for Connect REST API..."
for i in $(seq 1 30); do
  if kubectl exec kafka-client -n "$NAMESPACE" -- \
    curl -sf http://kafka-connect-svc:8083/ &>/dev/null; then
    echo "Connect API ready."
    break
  fi
  echo "  Waiting... retry $i/30"
  sleep 5
done

echo ""
echo "==> Setup complete."
echo ""
echo "    Kafka Connect REST API: http://kafka-connect-svc:8083"
echo "    Topic 'sink-test': 20 records (record-1 to record-20)"
echo ""
echo "    Your task: create a FileStreamSinkConnector to write to /tmp/sink-output.txt"
echo ""
echo "    kubectl exec -it kafka-client -n dojo-kafka -- bash"
echo "    curl http://kafka-connect-svc:8083/connectors"
echo ""
