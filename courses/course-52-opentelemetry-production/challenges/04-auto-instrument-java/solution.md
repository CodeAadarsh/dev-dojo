# Solution: Auto-Instrument Java with OTel Operator

## Step 1: Instrumentation CR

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
    env:
      - name: OTEL_INSTRUMENTATION_MESSAGING_EXPERIMENTAL_RECEIVE_TELEMETRY_ENABLED
        value: "true"
EOF
```

## Step 2: Annotate the Deployment

```bash
kubectl patch deployment java-order-service -n dojo-otel \
  -p '{"spec":{"template":{"metadata":{"annotations":{"instrumentation.opentelemetry.io/inject-java":"true"}}}}}'
```

## Step 3: Wait for Rollout

```bash
kubectl rollout status deployment/java-order-service -n dojo-otel
# Waiting for deployment "java-order-service" rollout to finish: 0 of 1 updated replicas are available...
# deployment "java-order-service" successfully rolled out
```

## Step 4: Confirm Injection

```bash
NEW_POD=$(kubectl get pod -l app=java-order-service -n dojo-otel -o jsonpath='{.items[0].metadata.name}')
kubectl describe pod "$NEW_POD" -n dojo-otel | grep -A2 "JAVA_TOOL_OPTIONS"
# JAVA_TOOL_OPTIONS:   -javaagent:/otel-auto-instrumentation-java/javaagent.jar
```

## What Was Injected

The OTel Operator added to the pod:

**Init container:** Copies javaagent.jar from the autoinstrumentation image into a shared `emptyDir` volume.

**Environment variables on the app container:**
```
JAVA_TOOL_OPTIONS = -javaagent:/otel-auto-instrumentation-java/javaagent.jar
OTEL_SERVICE_NAME = java-order-service
OTEL_EXPORTER_OTLP_ENDPOINT = http://otel-collector-svc:4317
OTEL_RESOURCE_ATTRIBUTES = k8s.namespace.name=dojo-otel,k8s.deployment.name=java-order-service,...
```

**Volume:** An `emptyDir` named `opentelemetry-auto-instrumentation-java` mounted at `/otel-auto-instrumentation-java`.
