#!/usr/bin/env bash
set -uo pipefail

NAMESPACE="dojo-otel"
fail() { echo "FAIL: $1" >&2; exit 1; }

echo "==> Verifying: OTel Operator Instrumentation CR"

# --- Check 1: Instrumentation CR exists in the namespace ---
kubectl get instrumentation -n "$NAMESPACE" > /dev/null 2>&1 \
  || fail "No Instrumentation CRs found in namespace $NAMESPACE. Create one with the nodejs spec."

INSTRUMENTATION_NAME=$(kubectl get instrumentation -n "$NAMESPACE" \
  -o jsonpath='{.items[0].metadata.name}' 2>/dev/null || echo "")

[ -n "$INSTRUMENTATION_NAME" ] \
  || fail "Could not read Instrumentation CR name from namespace $NAMESPACE."

echo "    [OK] Instrumentation CR '$INSTRUMENTATION_NAME' found"

# --- Check 2: Instrumentation CR has nodejs spec ---
NODEJS_IMAGE=$(kubectl get instrumentation "$INSTRUMENTATION_NAME" -n "$NAMESPACE" \
  -o jsonpath='{.spec.nodejs.image}' 2>/dev/null || echo "")

[ -n "$NODEJS_IMAGE" ] \
  || fail "Instrumentation CR '$INSTRUMENTATION_NAME' has no .spec.nodejs.image. Add a nodejs section with an autoinstrumentation image."

echo "    [OK] Instrumentation CR has nodejs image: $NODEJS_IMAGE"

# --- Check 3: Deployment has the inject-nodejs annotation ---
INJECT_ANNOTATION=$(kubectl get deployment nodejs-cart-service -n "$NAMESPACE" \
  -o jsonpath='{.spec.template.metadata.annotations.instrumentation\.opentelemetry\.io/inject-nodejs}' \
  2>/dev/null || echo "")

[ -n "$INJECT_ANNOTATION" ] \
  || fail "Deployment 'nodejs-cart-service' does not have annotation 'instrumentation.opentelemetry.io/inject-nodejs'. Add it to trigger OTel Operator Node.js injection."

echo "    [OK] Deployment has inject-nodejs annotation: $INJECT_ANNOTATION"

# --- Check 4: Running pod exists ---
POD_NAME=$(kubectl get pod -n "$NAMESPACE" -l app=nodejs-cart-service \
  --field-selector=status.phase=Running \
  -o jsonpath='{.items[0].metadata.name}' 2>/dev/null || echo "")

[ -n "$POD_NAME" ] \
  || fail "No Running pod found for nodejs-cart-service. Wait for the deployment rollout after adding the annotation."

echo "    Found pod: $POD_NAME"

# --- Check 5: NODE_OPTIONS contains require for auto-instrumentation ---
NODE_OPTIONS=$(kubectl get pod "$POD_NAME" -n "$NAMESPACE" \
  -o jsonpath='{.spec.containers[0].env[?(@.name=="NODE_OPTIONS")].value}' \
  2>/dev/null || echo "")

[ -n "$NODE_OPTIONS" ] \
  || fail "Pod $POD_NAME does not have NODE_OPTIONS env var. The OTel Operator may not be installed or the annotation was added after the pod was already running. Check: kubectl describe pod $POD_NAME -n $NAMESPACE"

echo "    NODE_OPTIONS: $NODE_OPTIONS"

echo "$NODE_OPTIONS" | grep -q "require" \
  || fail "NODE_OPTIONS ('$NODE_OPTIONS') does not contain '--require'. The operator should inject '--require /otel-auto-instrumentation-nodejs/autoinstrumentation.js'."

echo "    [OK] NODE_OPTIONS contains --require for Node.js auto-instrumentation"

# --- Check 6: OTEL_SERVICE_NAME is set ---
OTEL_SERVICE_NAME=$(kubectl get pod "$POD_NAME" -n "$NAMESPACE" \
  -o jsonpath='{.spec.containers[0].env[?(@.name=="OTEL_SERVICE_NAME")].value}' \
  2>/dev/null || echo "")

[ -n "$OTEL_SERVICE_NAME" ] \
  || fail "Pod $POD_NAME does not have OTEL_SERVICE_NAME env var. The operator should inject this. Check the Instrumentation CR has the correct exporter endpoint set."

echo "    [OK] OTEL_SERVICE_NAME: $OTEL_SERVICE_NAME"

# --- Check 7: OTEL_EXPORTER_OTLP_ENDPOINT is set ---
OTEL_ENDPOINT=$(kubectl get pod "$POD_NAME" -n "$NAMESPACE" \
  -o jsonpath='{.spec.containers[0].env[?(@.name=="OTEL_EXPORTER_OTLP_ENDPOINT")].value}' \
  2>/dev/null || echo "")

[ -n "$OTEL_ENDPOINT" ] \
  || fail "Pod $POD_NAME does not have OTEL_EXPORTER_OTLP_ENDPOINT env var. Set .spec.exporter.endpoint in the Instrumentation CR."

echo "    [OK] OTEL_EXPORTER_OTLP_ENDPOINT: $OTEL_ENDPOINT"

# --- Check 8: Init container for Node.js agent present ---
INIT_CONTAINERS=$(kubectl get pod "$POD_NAME" -n "$NAMESPACE" \
  -o jsonpath='{.spec.initContainers[*].name}' 2>/dev/null || echo "")

echo "$INIT_CONTAINERS" | grep -q "opentelemetry-auto-instrumentation" \
  || fail "Pod $POD_NAME does not have an opentelemetry-auto-instrumentation init container. The operator injection may have failed. Events: kubectl describe pod $POD_NAME -n $NAMESPACE"

echo "    [OK] Init container for Node.js agent present"

echo ""
echo "==> Verification passed."
echo "    Pod '$POD_NAME' is instrumented by the OTel Operator."
echo "    NODE_OPTIONS: $NODE_OPTIONS"
echo "    OTEL_SERVICE_NAME: $OTEL_SERVICE_NAME"
echo "    OTEL_EXPORTER_OTLP_ENDPOINT: $OTEL_ENDPOINT"
echo ""
echo "KUBE{instrumentation_cr_injects_otel_envvars_into_pods}"