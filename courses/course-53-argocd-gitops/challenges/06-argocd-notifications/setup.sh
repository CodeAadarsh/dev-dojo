#!/usr/bin/env bash
# setup.sh for 06-argocd-notifications
# Installs ArgoCD (with notifications controller) and deploys a fake webhook
# receiver Service for testing. Creates a skeleton argocd-notifications-cm.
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
  kubectl rollout status deployment/argocd-notifications-controller -n "$NS" --timeout=120s
else
  echo "ArgoCD already installed, skipping."
fi

# ── 2. Deploy a fake webhook receiver ────────────────────────────────────────
kubectl apply -n "$NS" -f - <<'EOF'
apiVersion: apps/v1
kind: Deployment
metadata:
  name: webhook-echo
  namespace: dojo-argocd
  labels:
    dojo.io/challenge: "06-argocd-notifications"
spec:
  replicas: 1
  selector:
    matchLabels:
      app: webhook-echo
  template:
    metadata:
      labels:
        app: webhook-echo
    spec:
      containers:
        - name: echo
          image: mendhak/http-https-echo:33
          ports:
            - containerPort: 8080
          env:
            - name: HTTP_PORT
              value: "8080"
---
apiVersion: v1
kind: Service
metadata:
  name: webhook-echo
  namespace: dojo-argocd
  labels:
    dojo.io/challenge: "06-argocd-notifications"
spec:
  selector:
    app: webhook-echo
  ports:
    - port: 80
      targetPort: 8080
EOF

echo "Waiting for webhook-echo Deployment..."
kubectl rollout status deployment/webhook-echo -n "$NS" --timeout=90s

# ── 3. Create skeleton argocd-notifications-cm (if not present) ──────────────
if ! kubectl get cm argocd-notifications-cm -n "$NS" >/dev/null 2>&1; then
  kubectl create cm argocd-notifications-cm -n "$NS"
fi

echo ""
echo "Setup complete."
echo ""
echo "Fake webhook receiver running at: http://webhook-echo.${NS}.svc.cluster.local/webhook"
echo ""
echo "Your mission: Edit the argocd-notifications-cm ConfigMap to add:"
echo ""
echo "  1. A webhook service configuration:"
echo "     service.webhook.fake-slack: |"
echo "       url: http://webhook-echo.${NS}.svc.cluster.local/webhook"
echo "       headers:"
echo "         - name: Content-Type"
echo "           value: application/json"
echo ""
echo "  2. A message template named 'app-sync-failed':"
echo "     template.app-sync-failed: |"
echo "       webhook:"
echo "         fake-slack:"
echo "           method: POST"
echo "           body: |"
echo "             {\"text\": \"App {{.app.metadata.name}} sync failed\"}"
echo ""
echo "  3. A trigger named 'on-sync-failed':"
echo "     trigger.on-sync-failed: |"
echo "       - when: app.status.operationState.phase in ['Error', 'Failed']"
echo "         send: [app-sync-failed]"
echo ""
echo "Command: kubectl edit cm argocd-notifications-cm -n ${NS}"
echo ""
echo "Then run: bash courses/course-53-argocd-gitops/challenges/06-argocd-notifications/verify.sh"
