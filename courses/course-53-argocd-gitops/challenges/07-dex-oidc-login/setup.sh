#!/usr/bin/env bash
# setup.sh for 07-dex-oidc-login
# Installs ArgoCD and configures a Dex static connector in argocd-cm.
# The challenge flag is embedded in the dex.config as a staticClient secret.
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
  echo "Installing ArgoCD ${ARGOCD_VERSION}..."
  kubectl apply -n "$NS" \
    -f "https://raw.githubusercontent.com/argoproj/argo-cd/${ARGOCD_VERSION}/manifests/install.yaml"
  echo "Waiting for ArgoCD API server..."
  kubectl rollout status deployment/argocd-server -n "$NS" --timeout=180s
else
  echo "ArgoCD already installed, skipping."
fi

# ── 2. Configure Dex in argocd-cm ────────────────────────────────────────────
kubectl apply -n "$NS" -f - <<'EOF'
apiVersion: v1
kind: ConfigMap
metadata:
  name: argocd-cm
  namespace: dojo-argocd
  labels:
    app.kubernetes.io/name: argocd-cm
    app.kubernetes.io/part-of: argocd
  annotations:
    dojo.io/challenge: "07-dex-oidc-login"
    dojo.io/hint: "The flag is in the dex.config field. Look at the staticClients section."
data:
  url: https://argocd.dojo.example.com
  dex.config: |
    issuer: https://argocd.dojo.example.com/api/dex
    storage:
      type: kubernetes
      config:
        inCluster: true
    web:
      http: 0.0.0.0:5556
    staticClients:
      - id: dojo-argocd-local
        name: ArgoCD Dojo Challenge
        secret: KUBE{dex_oidc_federates_argocd_identity}
        redirectURIs:
          - https://argocd.dojo.example.com/auth/callback
    connectors:
      - type: mockCallback
        id: mock
        name: Mock Connector (static login for testing)
    staticPasswords:
      - email: dojo@example.com
        hash: "$2a$10$2b2cU8CPhOTaGrs1HRQuAueS7JTT5ZHsHSzYiFPm1leZck7Mc8T4W"
        username: dojo-user
        userID: "15841185641784"
EOF

echo ""
echo "Setup complete."
echo ""
echo "ArgoCD's Dex OIDC configuration has been written to argocd-cm."
echo ""
echo "Your mission: Find the flag hidden in the ArgoCD configuration."
echo ""
echo "Starting points:"
echo "  kubectl get cm argocd-cm -n ${NS} -o yaml"
echo "  kubectl get cm argocd-cm -n ${NS} -o jsonpath='{.data.dex\.config}'"
echo ""
echo "The flag follows the KUBE{...} format."
echo ""
echo "Once you have found the flag, run verify.sh — it will confirm you found the right one."
echo "  bash courses/course-53-argocd-gitops/challenges/07-dex-oidc-login/verify.sh"
