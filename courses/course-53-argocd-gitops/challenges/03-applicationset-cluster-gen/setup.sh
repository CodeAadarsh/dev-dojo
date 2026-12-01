#!/usr/bin/env bash
# setup.sh for 03-applicationset-cluster-gen
# Installs ArgoCD, labels the in-cluster cluster Secret with dojo=fleet,
# and creates a target namespace for the generated Application.
# Idempotent — safe to re-run.
set -euo pipefail

NS="dojo-argocd"
ARGOCD_VERSION="v2.11.0"
TARGET_NS="dojo-fleet-guestbook"

ctx=$(kubectl config current-context 2>/dev/null || echo "none")
if [ "$ctx" != "kind-dojo" ]; then
  echo "WARNING: current context is '$ctx', expected 'kind-dojo'."
  echo "         Run: kubectl config use-context kind-dojo"
fi

# ── 1. Install ArgoCD if not present ─────────────────────────────────────────
kubectl create namespace "$NS" --dry-run=client -o yaml | kubectl apply -f -
if ! kubectl get deployment argocd-server -n "$NS" >/dev/null 2>&1; then
  echo "Installing ArgoCD ${ARGOCD_VERSION} in namespace ${NS}..."
  kubectl apply -n "$NS" \
    -f "https://raw.githubusercontent.com/argoproj/argo-cd/${ARGOCD_VERSION}/manifests/install.yaml"
  echo "Waiting for ArgoCD API server..."
  kubectl rollout status deployment/argocd-server -n "$NS" --timeout=180s
  kubectl rollout status deployment/argocd-applicationset-controller -n "$NS" --timeout=120s
else
  echo "ArgoCD already installed, skipping."
fi

# ── 2. Create target namespace ────────────────────────────────────────────────
kubectl create namespace "$TARGET_NS" --dry-run=client -o yaml | kubectl apply -f -

# ── 3. Find the in-cluster cluster Secret and label it ───────────────────────
echo "Labeling in-cluster cluster Secret with dojo=fleet..."
CLUSTER_SECRET=$(kubectl get secret -n "$NS" \
  -l argocd.argoproj.io/secret-type=cluster \
  -o jsonpath='{.items[0].metadata.name}' 2>/dev/null || echo "")

if [ -z "$CLUSTER_SECRET" ]; then
  echo "No cluster Secret found — ArgoCD may still be starting. Creating the in-cluster Secret manually..."
  # ArgoCD creates the in-cluster secret during initialization. Wait for it.
  for i in $(seq 1 20); do
    CLUSTER_SECRET=$(kubectl get secret -n "$NS" \
      -l argocd.argoproj.io/secret-type=cluster \
      -o jsonpath='{.items[0].metadata.name}' 2>/dev/null || echo "")
    if [ -n "$CLUSTER_SECRET" ]; then
      break
    fi
    echo "  Waiting for cluster Secret... (${i}/20)"
    sleep 6
  done
fi

if [ -z "$CLUSTER_SECRET" ]; then
  echo "ERROR: Could not find in-cluster cluster Secret after waiting."
  echo "       Try: kubectl get secret -n ${NS} -l argocd.argoproj.io/secret-type=cluster"
  exit 1
fi

kubectl label secret "$CLUSTER_SECRET" -n "$NS" dojo=fleet --overwrite
echo "    Labeled Secret '${CLUSTER_SECRET}' with dojo=fleet"

# ── 4. Show current cluster entries ──────────────────────────────────────────
echo ""
echo "Cluster Secrets in ${NS}:"
kubectl get secret -n "$NS" -l argocd.argoproj.io/secret-type=cluster \
  -o jsonpath='{range .items[*]}{.metadata.name}{"\t"}{.metadata.labels}{"\n"}{end}'

echo ""
echo "Setup complete."
echo ""
echo "The in-cluster cluster Secret is labeled dojo=fleet."
echo "Target namespace for generated Apps: ${TARGET_NS}"
echo ""
echo "Your mission: Create an ApplicationSet named 'fleet-apps' in '${NS}' that:"
echo "  1. Uses the clusters generator with selector: matchLabels: {dojo: fleet}"
echo "  2. Generates one Application per matching cluster"
echo "  3. Each Application deploys argoproj/argocd-example-apps/guestbook"
echo "     to namespace ${TARGET_NS} on that cluster"
echo "  4. The generated Application name must include the cluster name: '{{name}}-guestbook'"
echo ""
echo "Cluster name for in-cluster: $(kubectl get secret "$CLUSTER_SECRET" -n "$NS" -o jsonpath='{.data.name}' | base64 -d 2>/dev/null || echo 'in-cluster')"
echo ""
echo "Then run: bash courses/course-53-argocd-gitops/challenges/03-applicationset-cluster-gen/verify.sh"
