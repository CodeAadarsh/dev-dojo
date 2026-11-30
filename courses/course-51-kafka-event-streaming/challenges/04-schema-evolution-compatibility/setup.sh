#!/usr/bin/env bash
set -euo pipefail

NAMESPACE="dojo-kafka"

echo "==> Setting up: Schema Evolution Compatibility"

kubectl create namespace "$NAMESPACE" --dry-run=client -o yaml | kubectl apply -f -

# Ensure kafka-client pod exists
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

# Schema Registry deployment
kubectl apply -f - << 'EOF'
apiVersion: apps/v1
kind: Deployment
metadata:
  name: schema-registry
  namespace: dojo-kafka
  labels:
    app: schema-registry
spec:
  replicas: 1
  selector:
    matchLabels:
      app: schema-registry
  template:
    metadata:
      labels:
        app: schema-registry
    spec:
      containers:
      - name: schema-registry
        image: confluentinc/cp-schema-registry:7.6.0
        ports:
        - containerPort: 8081
        env:
        - name: SCHEMA_REGISTRY_HOST_NAME
          valueFrom:
            fieldRef:
              fieldPath: metadata.name
        - name: SCHEMA_REGISTRY_KAFKASTORE_BOOTSTRAP_SERVERS
          value: "kafka-0.kafka-headless.dojo-kafka.svc.cluster.local:9092"
        - name: SCHEMA_REGISTRY_LISTENERS
          value: "http://0.0.0.0:8081"
        - name: SCHEMA_REGISTRY_KAFKASTORE_TOPIC_REPLICATION_FACTOR
          value: "1"
        livenessProbe:
          httpGet:
            path: /
            port: 8081
          initialDelaySeconds: 30
          periodSeconds: 10
EOF

kubectl apply -f - << 'EOF'
apiVersion: v1
kind: Service
metadata:
  name: schema-registry-svc
  namespace: dojo-kafka
spec:
  selector:
    app: schema-registry
  ports:
  - port: 8081
    targetPort: 8081
EOF

echo "==> Waiting for Schema Registry to be ready..."
kubectl rollout status deployment/schema-registry -n "$NAMESPACE" --timeout=180s

# Wait for Schema Registry to become healthy
echo "==> Waiting for Schema Registry HTTP endpoint..."
for i in $(seq 1 30); do
  if kubectl exec kafka-client -n "$NAMESPACE" -- \
    curl -sf http://schema-registry-svc:8081/ &>/dev/null; then
    echo "Schema Registry is ready."
    break
  fi
  echo "  Waiting... retry $i/30"
  sleep 5
done

# Register the initial v1 schema
echo "==> Registering v1 schema for orders-value subject..."
V1_SCHEMA='{"schema":"{\"type\":\"record\",\"name\":\"Order\",\"namespace\":\"com.example.events\",\"fields\":[{\"name\":\"order_id\",\"type\":\"string\"},{\"name\":\"user_id\",\"type\":\"string\"},{\"name\":\"amount_paise\",\"type\":\"long\"},{\"name\":\"currency\",\"type\":\"string\"}]}"}'

kubectl exec kafka-client -n "$NAMESPACE" -- \
  curl -sf -X POST http://schema-registry-svc:8081/subjects/orders-value/versions \
  -H "Content-Type: application/vnd.schemaregistry.v1+json" \
  -d "$V1_SCHEMA"

echo ""
echo "==> Setup complete."
echo ""
echo "    Schema Registry: http://schema-registry-svc:8081 (from inside dojo-kafka namespace)"
echo "    Subject: orders-value (v1 registered)"
echo "    Compatibility mode: BACKWARD (default)"
echo ""
echo "    Your task: add field 'discount_paise' (nullable, default null) and register v2"
echo ""
echo "    Get current schema:"
echo "    kubectl exec -it kafka-client -n dojo-kafka -- curl http://schema-registry-svc:8081/subjects/orders-value/versions/latest"
echo ""
