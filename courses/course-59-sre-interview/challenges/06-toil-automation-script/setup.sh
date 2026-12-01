#!/usr/bin/env bash
set -euo pipefail

NAMESPACE="dojo-sre-toil"
WORK_DIR="$HOME/.kube-dojo-work/sre-interview/06-toil-automation-script"

echo "==> Setting up: Toil Automation Script"

kubectl create namespace "$NAMESPACE" --dry-run=client -o yaml | kubectl apply -f -

mkdir -p "$WORK_DIR"

# Deploy 50 worker pods with old-release label
# Use a Job to create 50 pods via a ReplicaSet-style approach
# Actually deploy a Deployment with 50 replicas for simplicity
kubectl apply -f - << 'EOF'
apiVersion: apps/v1
kind: Deployment
metadata:
  name: worker-pool
  namespace: dojo-sre-toil
  labels:
    app: worker-pool
spec:
  replicas: 50
  selector:
    matchLabels:
      app: worker
  template:
    metadata:
      labels:
        app: worker
        release-version: old-release
    spec:
      containers:
      - name: worker
        image: busybox:1.36.1
        command: ["sleep", "3600"]
      terminationGracePeriodSeconds: 5
EOF

# Challenge reward ConfigMap
FLAG_B64=$(printf '%s' 'KUBE{toil_automation_all_50_pods_labeled_new_version}' | base64)
kubectl apply -f - << EOF
apiVersion: v1
kind: ConfigMap
metadata:
  name: toil-challenge-reward
  namespace: dojo-sre-toil
data:
  flag_b64: "${FLAG_B64}"
EOF

echo ""
echo "==> Setup complete."
echo "    Namespace: $NAMESPACE"
echo "    50 worker pods deploying with label release-version=old-release"
echo "    Work dir: $WORK_DIR"
echo ""
echo "    Wait for pods to be Running:"
echo "    kubectl get pods -n $NAMESPACE"
echo ""
echo "    Then write your script at:"
echo "    $WORK_DIR/rotate_labels.sh"
echo ""
echo "    Run your script, then run verify.sh"
