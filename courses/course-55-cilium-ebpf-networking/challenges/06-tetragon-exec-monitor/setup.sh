#!/usr/bin/env bash
set -euo pipefail

NAMESPACE="dojo-cilium"

echo "==> Setting up: Tetragon Exec Monitor"

kubectl create namespace "$NAMESPACE" --dry-run=client -o yaml | kubectl apply -f -

# Install Tetragon if not present
if ! kubectl get ds tetragon -n kube-system > /dev/null 2>&1; then
  echo "==> Installing Tetragon v1.2.0..."
  helm repo add cilium https://helm.cilium.io --force-update
  helm upgrade --install tetragon cilium/tetragon \
    --namespace kube-system \
    --version 1.2.0 \
    --set tetragon.image.tag=v1.2.0 \
    --set tetragonOperator.image.tag=v1.2.0 \
    --set tetragon.export.stdout.enabled=true \
    --wait
else
  echo "==> Tetragon already installed, skipping."
fi

echo "==> Waiting for Tetragon DaemonSet..."
kubectl rollout status ds/tetragon -n kube-system --timeout=180s

# Deploy test pod with bash available
kubectl apply -f - << 'EOF'
apiVersion: v1
kind: Pod
metadata:
  name: tetragon-test
  namespace: dojo-cilium
  labels:
    app: tetragon-test
    tier: test
spec:
  containers:
  - name: bash
    image: bash:5.2.37
    command: ["sleep", "3600"]
  restartPolicy: Always
EOF

echo ""
echo "==> Waiting for test pod..."
kubectl wait --for=condition=Ready pod/tetragon-test -n "$NAMESPACE" --timeout=120s

echo ""
echo "==> Setup complete. Tetragon is running."
echo ""
echo "    Your task: write a TracingPolicy named 'monitor-bash-exec' that hooks"
echo "    security_bprm_check with matchArgs[0] matching /bin/bash."
echo ""
echo "    After applying, trigger an event:"
echo "    kubectl exec -n dojo-cilium tetragon-test -- /bin/bash -c 'echo test'"
echo ""
echo "    Watch events:"
echo "    kubectl -n kube-system logs ds/tetragon -c tetragon -f | grep -i bash"
echo ""
echo "    Then run: bash verify.sh"
