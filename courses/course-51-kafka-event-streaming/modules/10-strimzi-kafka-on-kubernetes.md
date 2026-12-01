# Kafka on Kubernetes with Strimzi: KafkaNodePool, KafkaConnect CR, Topic Operator

> **Module 10 · Course 51** — Running Kafka on Kubernetes without an operator is an exercise in pain: StatefulSets don't understand Kafka's broker roles, storage handling is fragile, and certificate management for mTLS is manual. Strimzi is the production-grade Kafka operator that handles all of this via Kubernetes-native custom resources.

---

## Strimzi Architecture

Strimzi consists of several operators running as Kubernetes Deployments:

```
Cluster Namespace (kafka)
├── Strimzi Cluster Operator (Deployment)
│   └── Watches: Kafka, KafkaNodePool, KafkaConnect, KafkaBridge, KafkaMirrorMaker2
├── Strimzi Topic Operator (Deployment, per Kafka cluster)
│   └── Watches: KafkaTopic → reconciles with Kafka Admin API
└── Strimzi User Operator (Deployment, per Kafka cluster)
    └── Watches: KafkaUser → manages credentials (TLS certs, SCRAM passwords)
```

The **Cluster Operator** reconciles `Kafka` and `KafkaNodePool` CRs into StatefulSets (or StrimziPodSets in newer versions). It manages:
- Broker and controller pod lifecycle.
- PersistentVolumeClaims for each broker's data directories.
- TLS certificates for inter-broker and client-broker communication.
- Rolling restarts for configuration changes.

---

## The Kafka CR

```yaml
apiVersion: kafka.strimzi.io/v1beta2
kind: Kafka
metadata:
  name: production-cluster
  namespace: dojo-kafka
spec:
  kafka:
    version: 3.7.0
    replicas: 3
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
      - name: external
        port: 9094
        type: loadbalancer
        tls: true
    config:
      offsets.topic.replication.factor: 3
      transaction.state.log.replication.factor: 3
      transaction.state.log.min.isr: 2
      default.replication.factor: 3
      min.insync.replicas: 2
      inter.broker.protocol.version: "3.7"
    storage:
      type: jbod
      volumes:
        - id: 0
          type: persistent-claim
          size: 100Gi
          deleteClaim: false
  zookeeper:
    replicas: 3
    storage:
      type: persistent-claim
      size: 10Gi
      deleteClaim: false
  entityOperator:
    topicOperator: {}
    userOperator: {}
```

For KRaft mode (no ZooKeeper), remove the `zookeeper` section and add `KafkaNodePool` resources.

---

## KafkaNodePool

`KafkaNodePool` replaces the monolithic `Kafka.spec.kafka` section's `replicas` with granular node pools, each with their own roles and storage. This is the KRaft-first model in Strimzi 0.36+.

```yaml
# Controller pool — Raft quorum voters
apiVersion: kafka.strimzi.io/v1beta2
kind: KafkaNodePool
metadata:
  name: controller
  namespace: dojo-kafka
  labels:
    strimzi.io/cluster: production-cluster
spec:
  replicas: 3
  roles:
    - controller
  storage:
    type: jbod
    volumes:
      - id: 0
        type: persistent-claim
        size: 20Gi
        deleteClaim: false

---
# Broker pool — data plane nodes
apiVersion: kafka.strimzi.io/v1beta2
kind: KafkaNodePool
metadata:
  name: broker
  namespace: dojo-kafka
  labels:
    strimzi.io/cluster: production-cluster
spec:
  replicas: 6
  roles:
    - broker
  storage:
    type: jbod
    volumes:
      - id: 0
        type: persistent-claim
        size: 500Gi
        deleteClaim: false
      - id: 1
        type: persistent-claim
        size: 500Gi
        deleteClaim: false  # 1 TB total per broker via JBOD
```

The corresponding `Kafka` CR uses `useKRaft: true` and `KafkaNodePools: Enabled` feature gates:

```yaml
apiVersion: kafka.strimzi.io/v1beta2
kind: Kafka
metadata:
  name: production-cluster
  namespace: dojo-kafka
  annotations:
    strimzi.io/node-pools: enabled
    strimzi.io/kraft: enabled
spec:
  kafka:
    version: 3.7.0
    metadataVersion: 3.7-IV4
    # No replicas field — controlled by KafkaNodePool
    listeners: [...]
    config: [...]
  # No zookeeper section
  entityOperator:
    topicOperator: {}
    userOperator: {}
```

---

## KafkaConnect CR

```yaml
apiVersion: kafka.strimzi.io/v1beta2
kind: KafkaConnect
metadata:
  name: debezium-connect
  namespace: dojo-kafka
  annotations:
    strimzi.io/use-connector-resources: "true"  # manage connectors via KafkaConnector CR
spec:
  version: 3.7.0
  replicas: 3
  bootstrapServers: production-cluster-kafka-bootstrap:9093
  tls:
    trustedCertificates:
      - secretName: production-cluster-cluster-ca-cert
        certificate: ca.crt
  config:
    group.id: connect-cluster
    offset.storage.topic: connect-offsets
    config.storage.topic: connect-configs
    status.storage.topic: connect-status
    config.storage.replication.factor: 3
    offset.storage.replication.factor: 3
    status.storage.replication.factor: 3
  build:
    output:
      type: docker
      image: my-registry/debezium-connect:latest
    plugins:
      - name: debezium-postgres
        artifacts:
          - type: tgz
            url: https://repo1.maven.org/maven2/io/debezium/debezium-connector-postgresql/2.6.2.Final/debezium-connector-postgresql-2.6.2.Final-plugin.tar.gz
```

The `build` section is a Strimzi-specific feature that builds a custom connector image at deploy time, downloading and extracting connector JARs into the base Connect image. This eliminates the need to maintain custom Dockerfiles for connector versions.

After creating the `KafkaConnect`, create a `KafkaConnector` CR:

```yaml
apiVersion: kafka.strimzi.io/v1beta2
kind: KafkaConnector
metadata:
  name: postgres-orders
  namespace: dojo-kafka
  labels:
    strimzi.io/cluster: debezium-connect
spec:
  class: io.debezium.connector.postgresql.PostgresConnector
  tasksMax: 1
  config:
    database.hostname: postgres-svc
    database.port: "5432"
    database.user: debezium
    database.password: "${file:/opt/kafka/external-configuration/postgres-creds/password}"
    database.dbname: app
    table.include.list: public.orders
    plugin.name: pgoutput
    topic.prefix: db
```

---

## Topic Operator

The Topic Operator watches `KafkaTopic` CRs and reconciles them with the Kafka Admin API — creating, updating, or deleting topics. It's bidirectional: Kafka-side changes (manual `kafka-topics.sh` changes) are reflected back to the CR.

```yaml
apiVersion: kafka.strimzi.io/v1beta2
kind: KafkaTopic
metadata:
  name: orders
  namespace: dojo-kafka
  labels:
    strimzi.io/cluster: production-cluster
spec:
  partitions: 24
  replicas: 3
  config:
    retention.ms: "604800000"      # 7 days
    min.insync.replicas: "2"
    cleanup.policy: delete
    segment.bytes: "1073741824"    # 1 GB segments
    compression.type: lz4
```

**KafkaTopic mutation**: changing `partitions` on an existing topic will trigger a partition increase (Kafka supports only increasing, not decreasing, partition count). The operator handles this automatically.

---

## KafkaUser and mTLS Authentication

```yaml
apiVersion: kafka.strimzi.io/v1beta2
kind: KafkaUser
metadata:
  name: orders-producer
  namespace: dojo-kafka
  labels:
    strimzi.io/cluster: production-cluster
spec:
  authentication:
    type: tls  # generates a TLS client certificate
  authorization:
    type: simple
    acls:
      - resource:
          type: topic
          name: orders
          patternType: literal
        operations: [Write, Describe]
        host: "*"
      - resource:
          type: transactionalId
          name: orders-producer-
          patternType: prefix
        operations: [Write]
        host: "*"
```

The User Operator generates a TLS client certificate, signs it with the cluster CA, and stores it in a Secret (`orders-producer` Secret in `dojo-kafka`). The producer application mounts this Secret and uses it for mTLS authentication:

```java
props.put("security.protocol", "SSL");
props.put("ssl.truststore.location", "/certs/truststore.p12");
props.put("ssl.truststore.password", System.getenv("TRUSTSTORE_PASSWORD"));
props.put("ssl.keystore.location", "/certs/keystore.p12");
props.put("ssl.keystore.password", System.getenv("KEYSTORE_PASSWORD"));
```

---

## Key Takeaways

- Strimzi manages Kafka lifecycle via CRs. The Cluster Operator handles pods/storage/certs; Topic Operator handles topics; User Operator handles credentials.
- `KafkaNodePool` enables separate controller and broker pools for KRaft mode — independent scaling, storage sizing, and JVM tuning per role.
- `KafkaConnect` with `strimzi.io/use-connector-resources: "true"` lets you manage connectors via `KafkaConnector` CRs — GitOps-friendly.
- `KafkaTopic` CR is the GitOps-friendly way to manage topics. Partition increases are handled automatically.
- `KafkaUser` with `type: tls` generates a signed client certificate automatically. The User Operator owns the certificate lifecycle (rotation included).
