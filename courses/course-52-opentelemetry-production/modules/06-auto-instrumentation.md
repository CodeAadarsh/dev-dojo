# Auto-Instrumentation: Java Agent, Node.js, Python, and Operator Injection

> **Module 06 · Course 52** — Zero-code instrumentation lets you add traces, metrics, and logs to existing applications without changing a line of application code. This module covers how auto-instrumentation works for the three major language stacks and how the OTel Operator automates injection in Kubernetes.

---

## What Auto-Instrumentation Is

Auto-instrumentation intercepts framework and library calls at the bytecode or runtime level and injects OTel spans automatically. A Java Spring Boot app gets HTTP server spans, database query spans, Kafka consumer spans, and Redis spans without any code changes.

The trade-off: auto-instrumentation covers common libraries well but cannot understand your business logic. For custom spans (e.g., "process-order" spanning 5 internal function calls), you still write manual instrumentation using the OTel API.

---

## Java: The `-javaagent` Approach

The OTel Java agent is a `.jar` file that uses Java's instrumentation API (`java.lang.instrument`) to transform bytecode at class-loading time. It patches frameworks like Spring Boot, gRPC, JDBC, Kafka, and Jedis by wrapping their internal methods with span creation.

**Running the agent:**
```bash
java -javaagent:/path/to/opentelemetry-javaagent.jar \
     -Dotel.service.name=order-service \
     -Dotel.exporter.otlp.endpoint=http://otel-collector:4317 \
     -jar app.jar
```

**Environment variable approach (preferred in K8s):**
```
JAVA_TOOL_OPTIONS=-javaagent:/otel/opentelemetry-javaagent.jar
OTEL_SERVICE_NAME=order-service
OTEL_EXPORTER_OTLP_ENDPOINT=http://otel-collector:4317
OTEL_LOGS_EXPORTER=otlp
OTEL_METRICS_EXPORTER=otlp
```

**What it instruments automatically:**
- Spring MVC / Spring Boot (HTTP server spans)
- Spring WebFlux (reactive HTTP)
- JDBC (SQL queries with `db.statement`)
- Hibernate / JPA
- gRPC server and client
- Kafka producer/consumer
- Redis (Jedis, Lettuce)
- RabbitMQ
- OkHttp, Apache HttpClient
- Log4j2, Logback (bridge to OTel logs)

**Agent version:** Use `opentelemetry-javaagent-2.x.x.jar` from [github.com/open-telemetry/opentelemetry-java-instrumentation](https://github.com/open-telemetry/opentelemetry-java-instrumentation/releases).

**Suppressing specific instrumentations:**
```
OTEL_INSTRUMENTATION_JDBC_ENABLED=false
```

---

## Node.js: `@opentelemetry/auto-instrumentations-node`

Node.js auto-instrumentation uses monkey-patching — it wraps `require()` to intercept module loads and patch them before your application code runs.

**Setup (single entry point):**
```javascript
// tracing.js — loaded before anything else
const { NodeSDK } = require('@opentelemetry/sdk-node');
const { getNodeAutoInstrumentations } = require('@opentelemetry/auto-instrumentations-node');
const { OTLPTraceExporter } = require('@opentelemetry/exporter-trace-otlp-grpc');

const sdk = new NodeSDK({
  traceExporter: new OTLPTraceExporter({
    url: 'http://otel-collector:4317',
  }),
  instrumentations: [getNodeAutoInstrumentations({
    '@opentelemetry/instrumentation-fs': { enabled: false },
  })],
});
sdk.start();
```

**Launch:**
```bash
node --require ./tracing.js app.js
# or
NODE_OPTIONS="--require ./tracing.js" node app.js
```

**What it instruments:**
- `http` / `https` (HTTP server and client spans)
- `express`, `fastify`, `koa`, `hapi`
- `pg`, `mysql2`, `mongodb`
- `redis`, `ioredis`
- `grpc-js`
- `kafkajs`
- `winston`, `pino`, `bunyan` (log correlation)

For operator injection (covered below), the `NODE_OPTIONS` env var is set by the operator, pointing to a pre-mounted auto-instrumentation init container.

---

## Python: `opentelemetry-instrumentation`

Python auto-instrumentation uses entry point hooks and monkey-patching:

**Install:**
```bash
pip install opentelemetry-distro opentelemetry-exporter-otlp
opentelemetry-bootstrap -a install  # detects installed libs and installs their OTel packages
```

**Run:**
```bash
opentelemetry-instrument \
  --traces_exporter otlp \
  --metrics_exporter otlp \
  --logs_exporter otlp \
  --exporter_otlp_endpoint http://otel-collector:4317 \
  --service_name my-service \
  python app.py
```

The `opentelemetry-instrument` command wraps your app. The `opentelemetry-bootstrap` tool scans your `site-packages` and installs the matching instrumentation libraries.

**What it instruments:**
- `flask`, `django`, `fastapi`, `starlette`
- `requests`, `httpx`, `aiohttp`
- `psycopg2`, `pymysql`, `pymongo`, `redis`
- `celery`, `grpc`
- Python `logging` module (trace ID injection)

---

## OTel Operator: Injection via Kubernetes CR

The OTel Operator extends Kubernetes with two custom resources:
- `OpenTelemetryCollector` — manages Collector deployments
- `Instrumentation` — defines auto-instrumentation configuration per language

### How Injection Works

1. The Operator watches pods with the annotation `instrumentation.opentelemetry.io/inject-java: "true"` (or python, nodejs, etc.)
2. On pod creation, the Operator's admission webhook fires
3. The webhook injects an **init container** that copies the language agent (from a known image) into a shared volume
4. The webhook injects environment variables (`JAVA_TOOL_OPTIONS`, `NODE_OPTIONS`, `PYTHONPATH`) pointing to the copied agent
5. The pod starts with the agent loaded — no changes to the application container image

### Creating an Instrumentation CR

```yaml
apiVersion: opentelemetry.io/v1alpha1
kind: Instrumentation
metadata:
  name: java-instrumentation
  namespace: dojo-otel
spec:
  exporter:
    endpoint: http://otel-collector:4317
  propagators:
    - tracecontext
    - baggage
    - b3
  sampler:
    type: parentbased_traceidratio
    argument: "0.1"
  java:
    image: ghcr.io/open-telemetry/opentelemetry-operator/autoinstrumentation-java:1.33.3
    env:
      - name: OTEL_INSTRUMENTATION_MESSAGING_EXPERIMENTAL_RECEIVE_TELEMETRY_ENABLED
        value: "true"
  nodejs:
    image: ghcr.io/open-telemetry/opentelemetry-operator/autoinstrumentation-nodejs:0.52.0
    env:
      - name: OTEL_NODE_RESOURCE_DETECTORS
        value: "env,host,os,process,serviceinstance,k8s"
  python:
    image: ghcr.io/open-telemetry/opentelemetry-operator/autoinstrumentation-python:0.47b0
```

### Annotating a Deployment for Injection

```yaml
apiVersion: apps/v1
kind: Deployment
metadata:
  name: order-service
  namespace: dojo-otel
spec:
  template:
    metadata:
      annotations:
        instrumentation.opentelemetry.io/inject-java: "true"
        # Or use the namespace-scoped name: "dojo-otel/java-instrumentation"
```

After applying, the pods are restarted by the webhook and the Java agent is active.

### Verifying Injection

```bash
kubectl describe pod <order-service-pod> -n dojo-otel
# Look for init container: opentelemetry-auto-instrumentation-java
# Look for env vars: JAVA_TOOL_OPTIONS=-javaagent:/otel-auto-instrumentation-java/javaagent.jar
```

---

## What Gets Injected: The Full Picture

For a Java pod annotated for injection, the Operator adds:

**Init container:**
```yaml
initContainers:
- name: opentelemetry-auto-instrumentation-java
  image: ghcr.io/open-telemetry/opentelemetry-operator/autoinstrumentation-java:1.33.3
  command: ["cp", "/javaagent.jar", "/otel-auto-instrumentation-java/javaagent.jar"]
  volumeMounts:
  - mountPath: /otel-auto-instrumentation-java
    name: opentelemetry-auto-instrumentation-java
```

**Volume:**
```yaml
volumes:
- name: opentelemetry-auto-instrumentation-java
  emptyDir: {}
```

**Environment variables injected into the app container:**
```yaml
env:
- name: JAVA_TOOL_OPTIONS
  value: " -javaagent:/otel-auto-instrumentation-java/javaagent.jar"
- name: OTEL_SERVICE_NAME
  value: order-service
- name: OTEL_EXPORTER_OTLP_ENDPOINT
  value: http://otel-collector:4317
- name: OTEL_RESOURCE_ATTRIBUTES
  value: "k8s.container.name=order-service,k8s.deployment.name=order-service,k8s.namespace.name=dojo-otel,k8s.node.name=$(OTEL_RESOURCE_ATTRIBUTES_NODE_NAME),k8s.pod.name=$(OTEL_RESOURCE_ATTRIBUTES_POD_NAME)"
```

---

## Multi-Container Pods and Injection Targeting

If a pod has multiple containers, the annotation targets all containers by default. To target a specific container:

```yaml
annotations:
  instrumentation.opentelemetry.io/inject-java: "true"
  instrumentation.opentelemetry.io/container-names: "order-service"
```

---

## Limitations of Auto-Instrumentation

| Limitation | Mitigation |
|-----------|-----------|
| Cannot span business logic | Add manual spans using the OTel API in performance-critical paths |
| Agent version must match K8s runtime | Pin `Instrumentation` CR image tags |
| Cold start penalty (~100ms for Java agent startup) | Use GraalVM native image if startup time is critical |
| Some libraries not supported | Check the instrumentation registry; file issues for missing ones |
| Python bootstrap must be re-run after adding new libs | Build a custom image with pre-bootstrapped instrumentation |
