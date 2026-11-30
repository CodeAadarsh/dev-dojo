#!/usr/bin/env bash
set -euo pipefail

WORK_DIR="$HOME/.kube-dojo-work/webassembly-k8s/06-kwasm-runtimeclass"
CLUSTER="dojo-wasm"
NAMESPACE="dojo-wasm"

echo "==> Setting up: KWasm RuntimeClass"
mkdir -p "$WORK_DIR"

command -v kind    >/dev/null 2>&1 || { echo "ERROR: kind not found — brew install kind"; exit 1; }
command -v kubectl >/dev/null 2>&1 || { echo "ERROR: kubectl not found — brew install kubectl"; exit 1; }
command -v helm    >/dev/null 2>&1 || { echo "ERROR: helm not found — brew install helm"; exit 1; }

echo "    Checking for existing kind cluster '$CLUSTER'..."
if kind get clusters 2>/dev/null | grep -q "^${CLUSTER}$"; then
  echo "    Cluster '$CLUSTER' already exists — reusing."
else
  echo "    Creating kind cluster '$CLUSTER'..."
  kind create cluster --name "$CLUSTER" --wait 60s
fi

echo "    Switching kubectl context to kind-$CLUSTER..."
kubectl config use-context "kind-${CLUSTER}"

echo "    Creating namespace $NAMESPACE..."
kubectl create namespace "$NAMESPACE" --dry-run=client -o yaml | kubectl apply -f -

echo "    Installing kwasm-operator via Helm..."
helm repo add kwasm http://kwasm.sh/kwasm-operator/ --force-update 2>/dev/null || true
helm repo update kwasm 2>/dev/null || true
helm upgrade --install kwasm-operator kwasm/kwasm-operator \
  --namespace kwasm \
  --create-namespace \
  --version 0.2.3 \
  --set kwasmOperator.installerImage=ghcr.io/kwasm/kwasm-operator:v0.2.3 \
  --wait \
  --timeout 120s

echo "    Annotating control-plane node for WASM provisioning..."
NODE=$(kubectl get nodes -o name | head -1 | sed 's|node/||')
kubectl annotate node "$NODE" kwasm.sh/kwasm=true --overwrite

cat > "$WORK_DIR/pod-spec-template.yaml" << 'EOF'
# This is a template — copy it to pod-spec.yaml and fill in the runtimeClassName
apiVersion: v1
kind: Pod
metadata:
  name: wasm-hello
  namespace: dojo-wasm
spec:
  runtimeClassName: FILL_IN_RUNTIMECLASS_NAME
  containers:
    - name: hello
      image: busybox:1.36
      command: ["sh", "-c", "echo hello from wasm pod; sleep 3600"]
  restartPolicy: Never
EOF

echo ""
echo "==> Setup complete."
echo ""
echo "    Cluster: kind-$CLUSTER"
echo "    Namespace: $NAMESPACE"
echo "    Work dir: $WORK_DIR"
echo ""
echo "    Next steps:"
echo "    1. Create a RuntimeClass:"
echo "       kubectl apply -f - <<'EOF'"
echo "       apiVersion: node.k8s.io/v1"
echo "       kind: RuntimeClass"
echo "       metadata:"
echo "         name: wasmtime"
echo "       handler: wasmtime"
echo "       EOF"
echo ""
echo "    2. Create $WORK_DIR/pod-spec.yaml referencing runtimeClassName: wasmtime"
echo "       (use the template at $WORK_DIR/pod-spec-template.yaml)"
echo ""
echo "    3. kubectl apply -f $WORK_DIR/pod-spec.yaml"
echo ""
echo "    4. bash verify.sh"
