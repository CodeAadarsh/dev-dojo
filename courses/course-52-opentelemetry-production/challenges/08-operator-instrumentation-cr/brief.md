# Challenge 08: OTel Operator Instrumentation CR

## Scenario

A Node.js cart service is deployed in `dojo-otel` without any OTel instrumentation. Your task is to instrument it using the OTel Operator — without changing the application container image or code.

This is the hardest challenge: you need to understand the full Instrumentation CR spec, set the correct environment variables, and annotate the deployment to trigger injection.

## Setup

```bash
bash setup.sh
```

## Your Task

### Step 1: Create the Instrumentation CR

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

### Step 2: Annotate the Deployment

```bash
kubectl patch deployment nodejs-cart-service -n dojo-otel \
  -p '{"spec":{"template":{"metadata":{"annotations":{"instrumentation.opentelemetry.io/inject-nodejs":"true"}}}}}'
```

### Step 3: Wait for Rollout

```bash
kubectl rollout status deployment/nodejs-cart-service -n dojo-otel
```

### Step 4: Verify Injection

```bash
kubectl get pod -l app=nodejs-cart-service -n dojo-otel \
  -o jsonpath='{.items[0].spec.containers[0].env[*].name}'
# Should include: NODE_OPTIONS OTEL_SERVICE_NAME OTEL_EXPORTER_OTLP_ENDPOINT
```

### Step 5: Run the verifier

```bash
bash verify.sh
```

## Background

For Node.js, the operator injects:
- `NODE_OPTIONS=--require /otel-auto-instrumentation-nodejs/autoinstrumentation.js`
- `OTEL_SERVICE_NAME` (from the pod/deployment name or CR env override)
- `OTEL_EXPORTER_OTLP_ENDPOINT` (from the CR)
- K8s resource attributes

The init container copies `autoinstrumentation.js` from the instrumentation image into a shared `emptyDir` volume at `/otel-auto-instrumentation-nodejs/`.
