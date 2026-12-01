# Solution: Strimzi mTLS Authentication

## Step 1: Install Strimzi (if not done by setup.sh)

```bash
kubectl apply -f "https://strimzi.io/install/latest?namespace=dojo-kafka" --server-side
```

Wait for the operator to be ready:
```bash
kubectl rollout status deployment/strimzi-cluster-operator -n dojo-kafka --timeout=300s
```

## Step 2: Create the KafkaUser

```bash
cat << 'EOF' | kubectl apply -f -
apiVersion: kafka.strimzi.io/v1beta2
kind: KafkaUser
metadata:
  name: dojo-producer
  namespace: dojo-kafka
  labels:
    strimzi.io/cluster: dojo-strimzi-cluster
spec:
  authentication:
    type: tls
  authorization:
    type: simple
    acls:
      - resource:
          type: topic
          name: secure-topic
          patternType: literal
        operations: [Write, Describe, Create]
        host: "*"
EOF
```

## Step 3: Wait for the User Operator to generate the certificate

```bash
kubectl wait --for=condition=Ready kafkauser/dojo-producer -n dojo-kafka --timeout=120s
```

## Step 4: Extract the client certificate and CA cert

```bash
# Extract PKCS12 keystore
kubectl get secret dojo-producer -n dojo-kafka \
  -o jsonpath='{.data.user\.p12}' | base64 -d > /tmp/user.p12

# Get keystore password
KEYSTORE_PASS=$(kubectl get secret dojo-producer -n dojo-kafka \
  -o jsonpath='{.data.user\.password}' | base64 -d)

# Extract cluster CA cert
kubectl get secret dojo-strimzi-cluster-cluster-ca-cert -n dojo-kafka \
  -o jsonpath='{.data.ca\.crt}' | base64 -d > /tmp/ca.crt

# Import CA into truststore
keytool -import -trustcacerts -alias kafka-ca \
  -file /tmp/ca.crt \
  -keystore /tmp/truststore.p12 \
  -storetype PKCS12 \
  -storepass changeit \
  -noprompt
```

## Step 5: Produce a message to secure-topic

```bash
echo "authenticated-message-$(date +%s)" | \
kafka-console-producer.sh \
  --bootstrap-server dojo-strimzi-cluster-kafka-bootstrap.dojo-kafka.svc.cluster.local:9093 \
  --topic secure-topic \
  --producer-property "security.protocol=SSL" \
  --producer-property "ssl.truststore.location=/tmp/truststore.p12" \
  --producer-property "ssl.truststore.password=changeit" \
  --producer-property "ssl.truststore.type=PKCS12" \
  --producer-property "ssl.keystore.location=/tmp/user.p12" \
  --producer-property "ssl.keystore.password=$KEYSTORE_PASS" \
  --producer-property "ssl.keystore.type=PKCS12"
```

## Step 6: Run verify.sh

```bash
./verify.sh
```

## Why mTLS Matters

Standard TLS (one-way): the client verifies the server's certificate. The server trusts any client.

mTLS (mutual TLS / two-way): the server also verifies the client's certificate. Only clients with a certificate signed by the cluster CA can connect. This prevents unauthorized access even if a client can reach the Kafka port — it needs a valid certificate.

The Strimzi User Operator manages the certificate lifecycle:
- Creates a private key for the user.
- Issues a Certificate Signing Request (CSR) to the cluster CA.
- Signs it and stores the certificate + private key in a PKCS12 keystore in the user's Secret.
- Rotates certificates before expiry.

You never touch the CA's private key directly. The User Operator holds it in a Secret (`dojo-strimzi-cluster-cluster-ca`) and signs user certificates on demand.
