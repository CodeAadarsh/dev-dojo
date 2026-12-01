#!/usr/bin/env bash
# setup.sh for 01-app-out-of-sync
# Installs ArgoCD in dojo-argocd, deploys the guestbook Application,
# waits for it to sync, then patches the deployment to cause drift.
# Idempotent — safe to re-run.
set -euo pipefail

NS="dojo-argocd"
APP_NS="dojo-guestbook"
ARGOCD_VERSION="v2.11.0"
ARGOCD_IMAGE="quay.io/argoproj/argocd:${ARGOCD_VERSION}"

ctx=$(kubectl config current-context 2>/dev/null || echo "none")
if [ "$ctx" != "kind-dojo" ]; then
  echo "WARNING: current context is '$ctx', expected 'kind-dojo'."
  echo "         Run: kubectl config use-context kind-dojo"
fi

# ── 1. Namespace ──────────────────────────────────────────────────────────────
kubectl create namespace "$NS" --dry-run=client -o yaml | kubectl apply -f -
kubectl create namespace "$APP_NS" --dry-run=client -o yaml | kubectl apply -f -

# ── 2. Install ArgoCD if not present ─────────────────────────────────────────
if ! kubectl get deployment argocd-server -n "$NS" >/dev/null 2>&1; then
  echo "Installing ArgoCD ${ARGOCD_VERSION} in namespace ${NS}..."
  kubectl apply -n "$NS" \
    -f "https://raw.githubusercontent.com/argoproj/argo-cd/${ARGOCD_VERSION}/manifests/install.yaml"
  kubectl set image deployment/argocd-server \
    argocd-server="${ARGOCD_IMAGE}" -n "$NS" 2>/dev/null || true
  kubectl set image deployment/argocd-repo-server \
    argocd-repo-server="${ARGOCD_IMAGE}" -n "$NS" 2>/dev/null || true
  kubectl set image statefulset/argocd-application-controller \
    argocd-application-controller="${ARGOCD_IMAGE}" -n "$NS" 2>/dev/null || true
  echo "Waiting for ArgoCD API server to be ready (up to 3 minutes)..."
  kubectl rollout status deployment/argocd-server -n "$NS" --timeout=180s
  kubectl rollout status deployment/argocd-repo-server -n "$NS" --timeout=180s
  kubectl rollout status statefulset/argocd-application-controller -n "$NS" --timeout=180s
else
  echo "ArgoCD already installed in ${NS}, skipping install."
fi

# ── 3. Create guestbook Application pointing to ArgoCD example apps ──────────
kubectl apply -n "$NS" -f - <<EOF
apiVersion: argoproj.io/v1alpha1
kind: Application
metadata:
  name: guestbook
  namespace: ${NS}
  finalizers:
    - resources-finalizer.argocd.argoproj.io
spec:
  project: default
  source:
    repoURL: https://github.com/argoproj/argocd-example-apps.git
    targetRevision: HEAD
    path: guestbook
  destination:
    server: https://kubernetes.default.svc
    namespace: ${APP_NS}
  syncPolicy:
    syncOptions:
      - CreateNamespace=true
EOF

echo "Waiting for ArgoCD to reconcile the Application (up to 2 minutes)..."
for i in $(seq 1 24); do
  sync=$(kubectl get app guestbook -n "$NS" -o jsonpath='{.status.sync.status}' 2>/dev/null || echo "")
  if [ "$sync" = "Synced" ] || [ "$sync" = "OutOfSync" ]; then
    break
  fi
  echo "  Waiting for sync status... (${i}/24)"
  sleep 5
done

# ── 4. Trigger initial sync if needed ────────────────────────────────────────
sync=$(kubectl get app guestbook -n "$NS" -o jsonpath='{.status.sync.status}' 2>/dev/null || echo "Unknown")
if [ "$sync" != "Synced" ]; then
  echo "Triggering initial sync..."
  kubectl patch app guestbook -n "$NS" --type merge \
    -p '{"operation":{"initiatedBy":{"username":"dojo-setup"},"sync":{"revision":"HEAD","prune":false}}}'
  echo "Waiting for sync to complete (up to 3 minutes)..."
  for i in $(seq 1 36); do
    sync=$(kubectl get app guestbook -n "$NS" -o jsonpath='{.status.sync.status}' 2>/dev/null || echo "")
    phase=$(kubectl get app guestbook -n "$NS" -o jsonpath='{.status.operationState.phase}' 2>/dev/null || echo "")
    if [ "$sync" = "Synced" ] && [ "$phase" = "Succeeded" ]; then
      break
    fi
    echo "  sync=${sync} phase=${phase} (${i}/36)"
    sleep 5
  done
fi

# ── 5. Inject drift: patch guestbook-ui Deployment to wrong replica count ────
echo "Injecting drift into guestbook-ui Deployment..."
kubectl patch deployment guestbook-ui -n "$APP_NS" --type=json \
  -p='[{"op":"replace","path":"/spec/replicas","value":3}]' 2>/dev/null || \
  kubectl scale deployment guestbook-ui -n "$APP_NS" --replicas=3 2>/dev/null || \
  echo "WARNING: Could not inject drift (guestbook-ui may not be deployed yet — wait and re-run setup.sh)"

echo ""
echo "Setup complete."
echo ""
echo "The guestbook Application is now DRIFTED:"
echo "  - Git says replicas=1"
echo "  - Cluster has replicas=3 (manually patched)"
echo ""
echo "Your mission: Sync the Application so it returns to the desired state from Git."
echo ""
echo "Useful commands:"
echo "  kubectl get app guestbook -n ${NS} -o jsonpath='{.status.sync.status}'"
echo "  kubectl get app guestbook -n ${NS} -o jsonpath='{.status.health.status}'"
echo "  # Trigger sync via kubectl (no argocd CLI needed):"
echo "  kubectl patch app guestbook -n ${NS} --type merge \\"
echo "    -p '{\"operation\":{\"initiatedBy\":{\"username\":\"admin\"},\"sync\":{\"revision\":\"HEAD\",\"prune\":false}}}'"
echo ""
echo "Then run: bash courses/course-53-argocd-gitops/challenges/01-app-out-of-sync/verify.sh"
