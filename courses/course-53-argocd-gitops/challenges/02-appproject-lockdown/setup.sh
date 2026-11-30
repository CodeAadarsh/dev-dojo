#!/usr/bin/env bash
# setup.sh for 02-appproject-lockdown
# Creates an overly permissive AppProject. Requires ArgoCD in dojo-argocd.
# Idempotent — safe to re-run.
set -euo pipefail

NS="dojo-argocd"
ARGOCD_VERSION="v2.11.0"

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
else
  echo "ArgoCD already installed, skipping."
fi

# ── 2. Create the overly permissive AppProject ────────────────────────────────
kubectl apply -n "$NS" -f - <<EOF
apiVersion: argoproj.io/v1alpha1
kind: AppProject
metadata:
  name: team-unrestricted
  namespace: ${NS}
  annotations:
    dojo.io/challenge: "02-appproject-lockdown"
    dojo.io/note: "This project is intentionally overly permissive. Your job is to lock it down."
spec:
  description: "Unrestricted project — NEEDS HARDENING"
  sourceRepos:
    - '*'
  destinations:
    - server: '*'
      namespace: '*'
  clusterResourceWhitelist:
    - group: '*'
      kind: '*'
EOF

echo ""
echo "Setup complete."
echo ""
echo "The AppProject 'team-unrestricted' is intentionally permissive."
echo "Current state:"
echo "  sourceRepos: ['*']       — can pull from ANY git repository"
echo "  destinations: server=*, namespace=*  — can deploy to ANY namespace on ANY cluster"
echo "  clusterResourceWhitelist: */* — can manage ANY cluster-scoped resource"
echo ""
echo "Target state you must achieve:"
echo "  sourceRepos: ['https://github.com/dojo-org/team-app.git']"
echo "  destinations: server=https://kubernetes.default.svc, namespace=dojo-team"
echo "  clusterResourceBlacklist: [{group:'*', kind:'*'}]  (block ALL cluster-scoped resources)"
echo ""
echo "Edit the AppProject to meet these constraints, then:"
echo "  bash courses/course-53-argocd-gitops/challenges/02-appproject-lockdown/verify.sh"
