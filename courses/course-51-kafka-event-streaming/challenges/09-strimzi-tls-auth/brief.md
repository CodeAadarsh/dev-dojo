# Strimzi mTLS Authentication

## Context

Your team is securing a Kafka cluster with mutual TLS (mTLS). Every client must present a valid certificate signed by the cluster's Certificate Authority. Strimzi automates this: you create a `KafkaUser` CR with `authentication.type: tls`, and the User Operator generates a client certificate, signs it with the cluster CA, and stores it in a Kubernetes Secret.

## Environment

After `setup.sh`:
- Strimzi Cluster Operator deployed in `dojo-kafka`
- `Kafka` CR `dojo-strimzi-cluster` deployed with TLS listener on port 9093
- Cluster CA cert in Secret `dojo-strimzi-cluster-cluster-ca-cert`
- Topic `secure-topic` created via `KafkaTopic` CR

## Mission

1. Create a `KafkaUser` CR named `dojo-producer` with `authentication.type: tls`.
2. Wait for the User Operator to generate the client certificate (Secret `dojo-producer` will appear).
3. Extract the client certificate and CA cert from the Secrets.
4. Use them to produce a message to `secure-topic` via the TLS listener.
5. Run `verify.sh`.

## Creating the KafkaUser

```yaml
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
```

Apply with: `kubectl apply -f user.yaml`

## Extracting Certificates

```bash
# Wait for the user secret to appear
kubectl wait --for=condition=Ready kafkauser/dojo-producer -n dojo-kafka --timeout=120s

# Extract client keystore (PKCS12)
kubectl get secret dojo-producer -n dojo-kafka \
  -o jsonpath='{.data.user\.p12}' | base64 -d > /tmp/user.p12

# Extract keystore password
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

## Producing with mTLS

```bash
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

Type a message and press Ctrl+D.
