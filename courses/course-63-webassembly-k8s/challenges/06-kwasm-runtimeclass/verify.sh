#!/usr/bin/env bash
set -uo pipefail

WORK_DIR="$HOME/.kube-dojo-work/webassembly-k8s/06-kwasm-runtimeclass"
POD_SPEC="$WORK_DIR/pod-spec.yaml"
fail() { echo "FAIL: $1" >&2; exit 1; }

echo "==> Verifying: KWasm RuntimeClass"

command -v kubectl >/dev/null 2>&1 || fail "kubectl not found"

kubectl config use-context "kind-dojo-wasm" 2>/dev/null || \
  fail "kubectl context 'kind-dojo-wasm' not found — run setup.sh first"

echo "    Checking kwasm-operator deployment..."
kubectl get deployment kwasm-operator -n kwasm >/dev/null 2>&1 || \
  fail "kwasm-operator deployment not found in namespace kwasm — run setup.sh first"

echo "    Checking RuntimeClass 'wasmtime'..."
kubectl get runtimeclass wasmtime >/dev/null 2>&1 || \
  fail "RuntimeClass 'wasmtime' not found — apply it: kubectl apply -f runtimeclass.yaml"

HANDLER=$(kubectl get runtimeclass wasmtime -o jsonpath='{.handler}')
[ "$HANDLER" = "wasmtime" ] || \
  fail "RuntimeClass 'wasmtime' has handler '$HANDLER', expected 'wasmtime'"

echo "    RuntimeClass handler: $HANDLER — correct."

[ -f "$POD_SPEC" ] || \
  fail "pod-spec.yaml not found at $POD_SPEC — create the file (see pod-spec-template.yaml)"

grep -q "runtimeClassName" "$POD_SPEC" || \
  fail "pod-spec.yaml must contain a runtimeClassName field"

grep -q "wasmtime" "$POD_SPEC" || \
  fail "pod-spec.yaml must reference runtimeClassName: wasmtime"

grep -q "name: wasm-hello" "$POD_SPEC" || \
  fail "pod-spec.yaml must have a Pod named 'wasm-hello'"

echo "    Checking Pod 'wasm-hello' in namespace 'dojo-wasm'..."
kubectl get pod wasm-hello -n dojo-wasm >/dev/null 2>&1 || \
  fail "Pod 'wasm-hello' not found in namespace dojo-wasm — apply the pod spec: kubectl apply -f $POD_SPEC"

POD_RUNTIME=$(kubectl get pod wasm-hello -n dojo-wasm -o jsonpath='{.spec.runtimeClassName}')
[ "$POD_RUNTIME" = "wasmtime" ] || \
  fail "Pod wasm-hello has runtimeClassName '$POD_RUNTIME', expected 'wasmtime'"

echo "    Pod wasm-hello.spec.runtimeClassName = wasmtime — correct."

echo ""
echo "==> KWasm RuntimeClass challenge complete."
echo "    kwasm-operator deployed in kwasm namespace."
echo "    RuntimeClass 'wasmtime' with handler 'wasmtime' exists."
echo "    Pod 'wasm-hello' references runtimeClassName 'wasmtime'."
echo ""
echo "KUBE{kwasm_runtimeclass_wasmtime_spin_shim}"
