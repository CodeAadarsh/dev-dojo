#!/usr/bin/env bash
set -uo pipefail

NAMESPACE="dojo-otel"
fail() { echo "FAIL: $1" >&2; exit 1; }

echo "==> Verifying: Auto-Instrument Java with OTel Operator"

# --- Check 1: Instrumentation CR exists ---
kubectl get instrumentation -n "$NAMESPACE" > /dev/null 2>&1 \
  || fail "No Instrumentation CRs found in namespace $NAMESPACE. Create one first: kubectl apply -f <instrumentation-cr.yaml>"

INSTRUMENTATION_NAME=$(kubectl get instrumentation -n "$NAMESPACE" \
  -o jsonpath='{.items[0].metadata.name}' 2>/dev/null || echo "")

[ -n "$INSTRUMENTATION_NAME" ] \
  || fail "Could not read Instrumentation CR name in namespace $NAMESPACE."

echo "    [OK] Instrumentation CR '$INSTRUMENTATION_NAME' found in $NAMESPACE"

# --- Check 2: Instrumentation CR has java spec ---
JAVA_IMAGE=$(kubectl get instrumentation "$INSTRUMENTATION_NAME" -n "$NAMESPACE" \
  -o jsonpath='{.spec.java.image}' 2>/dev/null || echo "")

[ -n "$JAVA_IMAGE" ] \
  || fail "Instrumentation CR '$INSTRUMENTATION_NAME' has no .spec.java.image. Add a java section with an image."

echo "    [OK] Instrumentation CR has java image: $JAVA_IMAGE"

# --- Check 3: Deployment has the inject annotation ---
INJECT_ANNOTATION=$(kubectl get deployment java-order-service -n "$NAMESPACE" \
  -o jsonpath='{.spec.template.metadata.annotations.instrumentation\.opentelemetry\.io/inject-java}' \
  2>/dev/null || echo "")

[ -n "$INJECT_ANNOTATION" ] \
  || fail "Deployment 'java-order-service' does not have the annotation 'instrumentation.opentelemetry.io/inject-java'. Add it to trigger OTel Operator injection."

echo "    [OK] Deployment has inject-java annotation: $INJECT_ANNOTATION"

# --- Check 4: Pod has JAVA_TOOL_OPTIONS with javaagent ---
POD_NAME=$(kubectl get pod -n "$NAMESPACE" -l app=java-order-service \
  --field-selector=status.phase=Running \
  -o jsonpath='{.items[0].metadata.name}' 2>/dev/null || echo "")

[ -n "$POD_NAME" ] \
  || fail "No Running pod found with label app=java-order-service in namespace $NAMESPACE. Wait for the pod to restart after annotation."

echo "    Found pod: $POD_NAME"

JAVA_TOOL_OPTIONS=$(kubectl get pod "$POD_NAME" -n "$NAMESPACE" \
  -o jsonpath='{.spec.containers[0].env[?(@.name=="JAVA_TOOL_OPTIONS")].value}' \
  2>/dev/null || echo "")

[ -n "$JAVA_TOOL_OPTIONS" ] \
  || fail "Pod $POD_NAME does not have JAVA_TOOL_OPTIONS env var. The OTel Operator may not be installed, or the pod has not been restarted after annotation. Check: kubectl describe pod $POD_NAME -n $NAMESPACE"

echo "    JAVA_TOOL_OPTIONS: $JAVA_TOOL_OPTIONS"

echo "$JAVA_TOOL_OPTIONS" | grep -q "javaagent" \
  || fail "JAVA_TOOL_OPTIONS ('$JAVA_TOOL_OPTIONS') does not contain 'javaagent'. The operator should inject '-javaagent:/otel-auto-instrumentation-java/javaagent.jar'."

echo "    [OK] JAVA_TOOL_OPTIONS contains javaagent"

# --- Check 5: Pod has OTEL_SERVICE_NAME ---
OTEL_SERVICE_NAME=$(kubectl get pod "$POD_NAME" -n "$NAMESPACE" \
  -o jsonpath='{.spec.containers[0].env[?(@.name=="OTEL_SERVICE_NAME")].value}' \
  2>/dev/null || echo "")

[ -n "$OTEL_SERVICE_NAME" ] \
  || fail "Pod $POD_NAME does not have OTEL_SERVICE_NAME env var. The operator should inject this automatically."

echo "    [OK] OTEL_SERVICE_NAME: $OTEL_SERVICE_NAME"

# --- Check 6: Init container for Java agent exists ---
INIT_CONTAINER=$(kubectl get pod "$POD_NAME" -n "$NAMESPACE" \
  -o jsonpath='{.spec.initContainers[*].name}' 2>/dev/null || echo "")

echo "$INIT_CONTAINER" | grep -q "opentelemetry-auto-instrumentation" \
  || fail "Pod $POD_NAME does not have an 'opentelemetry-auto-instrumentation' init container. The operator injection may have failed. Check pod events: kubectl describe pod $POD_NAME -n $NAMESPACE"

echo "    [OK] Init container for Java agent present: $INIT_CONTAINER"

echo ""
echo "==> Verification passed."
echo "    Pod '$POD_NAME' has been successfully instrumented by the OTel Operator."
echo "    JAVA_TOOL_OPTIONS: $JAVA_TOOL_OPTIONS"
echo "    OTEL_SERVICE_NAME: $OTEL_SERVICE_NAME"
echo ""
echo "KUBE{java_agent_injected_via_instrumentation_cr}"