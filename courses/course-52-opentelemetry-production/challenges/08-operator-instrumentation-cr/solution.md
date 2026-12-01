# Solution: OTel Operator Instrumentation CR

## Step 1: Create the Instrumentation CR

```bash
kubectl apply -f - << 'EOF'
apiVersion: opentelemetry.io/v1alpha1
kind: Instrumentation
metadata:
  name: nodejs-instrumentation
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
  nodejs:
    image: ghcr.io/open-telemetry/opentelemetry-operator/autoinstrumentation-nodejs:0.52.0
    env:
      - name: OTEL_SERVICE_NAME
        value: cart-service
      - name: OTEL_EXPORTER_OTLP_ENDPOINT
        value: http://otel-collector-svc:4317
      - name: OTEL_NODE_RESOURCE_DETECTORS
        value: "env,host,os,process"
EOF
```

## Step 2: Annotate the Deployment

```bash
kubectl patch deployment nodejs-cart-service -n dojo-otel \
  -p '{"spec":{"template":{"metadata":{"annotations":{"instrumentation.opentelemetry.io/inject-nodejs":"true"}}}}}'
```

## Step 3: Confirm Rollout

```bash
kubectl rollout status deployment/nodejs-cart-service -n dojo-otel
```

## Step 4: Inspect the Injected Pod

```bash
POD=$(kubectl get pod -l app=nodejs-cart-service -n dojo-otel -o jsonpath='{.items[0].metadata.name}')

# See all injected env vars
kubectl get pod "$POD" -n dojo-otel -o jsonpath='{.spec.containers[0].env[*]}' | tr ',' '\n'

# See init containers
kubectl get pod "$POD" -n dojo-otel -o jsonpath='{.spec.initContainers[*].name}'
# opentelemetry-auto-instrumentation-nodejs

# See volumes
kubectl get pod "$POD" -n dojo-otel -o jsonpath='{.spec.volumes[*].name}'
# opentelemetry-auto-instrumentation-nodejs
```

## What Was Injected

**Init container:**
```yaml
name: opentelemetry-auto-instrumentation-nodejs
image: ghcr.io/open-telemetry/opentelemetry-operator/autoinstrumentation-nodejs:0.52.0
command: ["cp", "-a", "/autoinstrumentation/.", "/otel-auto-instrumentation-nodejs/"]
volumeMounts:
- name: opentelemetry-auto-instrumentation-nodejs
  mountPath: /otel-auto-instrumentation-nodejs
```

**Env vars injected on the app container:**
```
NODE_OPTIONS = --require /otel-auto-instrumentation-nodejs/autoinstrumentation.js
OTEL_SERVICE_NAME = cart-service
OTEL_EXPORTER_OTLP_ENDPOINT = http://otel-collector-svc:4317
OTEL_RESOURCE_ATTRIBUTES = k8s.namespace.name=dojo-otel,...
```

## Language-Specific Annotation Keys

| Language | Annotation key |
|----------|---------------|
| Java | `instrumentation.opentelemetry.io/inject-java` |
| Node.js | `instrumentation.opentelemetry.io/inject-nodejs` |
| Python | `instrumentation.opentelemetry.io/inject-python` |
| .NET | `instrumentation.opentelemetry.io/inject-dotnet` |
| Go | `instrumentation.opentelemetry.io/inject-go` |
