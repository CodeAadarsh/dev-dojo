#!/usr/bin/env bash
# Verifier for challenge 07-k8s-operator-reconcile
set -uo pipefail

SLUG="07-k8s-operator-reconcile"
WORK="$HOME/.kube-dojo-work/rust-cloud-native/$SLUG"
NAMESPACE="dojo-operator"
FLAG='KUBE{operator_configmap_created}'

fail() { echo "FAIL: $1" >&2; exit 1; }

[[ -d "$WORK" ]]           || fail "work directory missing — run setup.sh first"
[[ -f "$WORK/src/main.rs" ]] || fail "src/main.rs missing"

grep -q "todo!" "$WORK/src/main.rs" && fail "src/main.rs still contains todo!() — implement the reconcile function"

command -v kubectl >/dev/null 2>&1 || fail "kubectl not found"
kubectl cluster-info >/dev/null 2>&1 || fail "no reachable Kubernetes cluster"

echo "Checking for Greeter CRD..."
kubectl get crd greeters.dojo.example.io >/dev/null 2>&1 || fail "Greeter CRD not found — run setup.sh first"

echo "Checking for 'alice' Greeter instance..."
kubectl get greeter alice -n "$NAMESPACE" >/dev/null 2>&1 || {
  echo "Greeter 'alice' not found — applying it..."
  kubectl apply -f - << 'GREOF'
apiVersion: dojo.example.io/v1alpha1
kind: Greeter
metadata:
  name: alice
  namespace: dojo-operator
spec:
  name: "Alice"
GREOF
}

echo "Waiting up to 30s for ConfigMap 'alice' to appear in namespace $NAMESPACE..."
for i in $(seq 1 30); do
  greeting=$(kubectl get configmap alice -n "$NAMESPACE" -o jsonpath='{.data.greeting}' 2>/dev/null || true)
  if [[ "$greeting" == "Hello, Alice!" ]]; then
    echo "ConfigMap 'alice' found with greeting: '$greeting'"
    echo
    echo "Operator reconcile verified. Submit this flag:"
    echo
    echo "    $FLAG"
    exit 0
  fi
  sleep 1
  echo -n "."
done

echo ""
fail "ConfigMap 'alice' with greeting='Hello, Alice!' not found after 30s — is your controller running? (cargo run)"