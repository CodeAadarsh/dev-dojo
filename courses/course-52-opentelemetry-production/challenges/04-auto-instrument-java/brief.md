# Challenge 04: Auto-Instrument Java with OTel Operator

## Scenario

A Java service (`java-order-service`) is running in `dojo-otel` without any OTel instrumentation. The OTel Operator is installed in the cluster. Your task is to instrument it using the Operator's `Instrumentation` CR — without changing the application code or rebuilding the image.

## Setup

```bash
bash setup.sh
```

## Your Task

### Step 1: Create an Instrumentation CR

```bash
kubectl apply -f - << 'EOF'
apiVersion: opentelemetry.io/v1alpha1
kind: Instrumentation
metadata:
  name: java-instrumentation
  namespace: dojo-otel
spec:
  exporter:
    endpoint: http://otel-collector-svc:4317
  propagators:
    - tracecontext
    - baggage
  sampler:
    type: parentbased_traceidratio
    argument: "1.0"
  java:
    image: ghcr.io/open-telemetry/opentelemetry-operator/autoinstrumentation-java:1.33.3
EOF
```

### Step 2: Annotate the Deployment

```bash
kubectl patch deployment java-order-service -n dojo-otel \
  -p '{"spec":{"template":{"metadata":{"annotations":{"instrumentation.opentelemetry.io/inject-java":"true"}}}}}'
```

### Step 3: Wait for Pod Restart

```bash
kubectl rollout status deployment/java-order-service -n dojo-otel
```

### Step 4: Verify Injection

```bash
kubectl describe pod -l app=java-order-service -n dojo-otel | grep -A5 "JAVA_TOOL_OPTIONS"
```

### Step 5: Run the verifier

```bash
bash verify.sh
```

## Background

When you annotate a pod with `instrumentation.opentelemetry.io/inject-java: "true"`, the OTel Operator's admission webhook fires on the next pod creation. It:

1. Copies the Java agent jar from the `autoinstrumentation-java` image into a shared volume via an init container
2. Injects `JAVA_TOOL_OPTIONS=-javaagent:/otel-auto-instrumentation-java/javaagent.jar` into the app container
3. Injects `OTEL_SERVICE_NAME`, `OTEL_EXPORTER_OTLP_ENDPOINT`, and K8s resource attributes

The application container image is unchanged — the agent arrives via the shared volume.
