#!/bin/bash
set -e

if ! kind get clusters 2>/dev/null | grep -q "^dojo$"; then
  echo "[kube-dojo] Creating kind cluster 'dojo'..."
  kind create cluster --name dojo
fi

export KUBECONFIG="${HOME}/.kube/config"
kubectl config use-context kind-dojo 2>/dev/null || true

exec ttyd -p 7681 -t fontSize=14 bash
