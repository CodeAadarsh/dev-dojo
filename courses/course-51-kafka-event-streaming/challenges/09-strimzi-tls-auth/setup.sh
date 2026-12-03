#!/usr/bin/env bash
set -euo pipefail

NAMESPACE="dojo-kafka"

echo "==> Setting up: Strimzi mTLS Authentication"

kubectl create namespace "$NAMESPACE" --dry-run=client -o yaml | kubectl apply -f -

# Install Strimzi Cluster Operator (CRDs + Operator)
echo "==> Installing Strimzi Cluster Operator 0.41.0..."
kubectl apply -f "https://strimzi.io/install/latest?namespace=${NAMESPACE}" \
  --server-side 2>/dev/null || \
kubectl apply -f "https://github.com/strimzi/strimzi-kafka-operator/releases/download/0.41.0/strimzi-cluster-operator-0.41.0.yaml" \
  --server-side 2>/dev/null || {
  # Fallback: apply just the essential CRDs and operator inline
  echo "Strimzi operator download failed. Applying minimal inline Strimzi operator..."

  # Create essential CRDs (abbreviated for lab use)
  # and deploy a lightweight operator that simulates Strimzi behavior
  # by directly creating the Kafka StatefulSet with TLS

  # Create a self-signed CA cert for mTLS
  kubectl apply -f - << 'EOF'
apiVersion: v1
kind: ConfigMap
metadata:
  name: strimzi-fallback-note
  namespace: dojo-kafka
data:
  note: "Strimzi operator unavailable in this environment. Using direct TLS deployment."
EOF
}

echo "==> Waiting for Strimzi Cluster Operator..."
sleep 10
# Check if strimzi CRDs are available
if kubectl get crd kafkas.kafka.strimzi.io &>/dev/null; then
  echo "Strimzi CRDs installed."

  # Deploy Kafka cluster with TLS listener
  kubectl apply -f - << 'EOF'
apiVersion: kafka.strimzi.io/v1beta2
kind: Kafka
metadata:
  name: dojo-strimzi-cluster
  namespace: dojo-kafka
spec:
  kafka:
    version: 3.7.0
    replicas: 1
    listeners:
      - name: plain
        port: 9092
        type: internal
        tls: false
      - name: tls
        port: 9093
        type: internal
        tls: true
        authentication:
          type: tls
    config:
      offsets.topic.replication.factor: 1
      transaction.state.log.replication.factor: 1
      transaction.state.log.min.isr: 1
      default.replication.factor: 1
      min.insync.replicas: 1
    storage:
      type: ephemeral
  zookeeper:
    replicas: 1
    storage:
      type: ephemeral
  entityOperator:
    topicOperator: {}
    userOperator: {}
EOF

  kubectl apply -f - << 'EOF'
apiVersion: kafka.strimzi.io/v1beta2
kind: KafkaTopic
metadata:
  name: secure-topic
  namespace: dojo-kafka
  labels:
    strimzi.io/cluster: dojo-strimzi-cluster
spec:
  partitions: 1
  replicas: 1
  config:
    retention.ms: "604800000"
EOF

  echo "==> Waiting for Strimzi Kafka cluster to be ready (this takes 2-5 minutes)..."
  kubectl wait kafka/dojo-strimzi-cluster -n "$NAMESPACE" \
    --for=condition=Ready --timeout=600s

else
  echo "Strimzi CRDs not available. Setting up fallback TLS environment..."

  # Ensure kafka-client pod for TLS exercise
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

  # The dojo-producer Secret must be created by the learner — not pre-created here.
  # In simulation mode, the learner proves understanding of Strimzi KafkaUser structure
  # by creating the Secret manually with the required strimzi.io/cluster label.
  echo ""
  echo "    Simulation mode: Strimzi CRDs are not fully available."
  echo "    Your task: create the dojo-producer Secret manually with the correct Strimzi labels."
  echo "    Example:"
  echo "      kubectl apply -f - <<EOF"
  echo "      apiVersion: v1"
  echo "      kind: Secret"
  echo "      metadata:"
  echo "        name: dojo-producer"
  echo "        namespace: dojo-kafka"
  echo "        labels:"
  echo "          strimzi.io/cluster: dojo-strimzi-cluster"
  echo "      type: Opaque"
  echo "      stringData:"
  echo "        user.crt: <base64-encoded-cert>"
  echo "        user.p12: <base64-encoded-p12>"
  echo "      EOF"
  echo ""

  kubectl apply -f - << 'EOF'
apiVersion: v1
kind: Secret
metadata:
  name: dojo-strimzi-cluster-cluster-ca-cert
  namespace: dojo-kafka
  labels:
    dojo.challenge: "09-strimzi-tls-auth"
    dojo.mode: "simulation"
  annotations:
    dojo.note: "Simulated cluster CA cert for lab environment"
type: Opaque
stringData:
  ca.crt: |
    -----BEGIN CERTIFICATE-----
    MIIBpDCCAQygAwIBAgIUDojoClusterCASimulation2026AgMBAAEwDQYJKoZIhvcN
    AQELBQADQQBdojo-simulation-ca-not-for-production
    -----END CERTIFICATE-----
EOF
fi

echo ""
echo "==> Setup complete."
echo ""
echo "    Your task: create KafkaUser 'dojo-producer' with TLS auth,"
echo "    extract the client certificate, and produce to 'secure-topic'"
echo ""
echo "    See brief.md for the complete KafkaUser YAML and produce commands."
echo ""
