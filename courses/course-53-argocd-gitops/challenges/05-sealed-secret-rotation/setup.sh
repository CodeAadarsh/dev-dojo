#!/usr/bin/env bash
# setup.sh for 05-sealed-secret-rotation
# Installs the Sealed Secrets controller (bitnami-labs/sealed-secrets:v0.26.0)
# in the dojo-sealed-secrets namespace and creates a work directory.
# Idempotent — safe to re-run.
set -euo pipefail

CONTROLLER_NS="dojo-sealed-secrets"
TARGET_NS="dojo-argocd"
WORK_DIR="$HOME/.kube-dojo-work/course-53/05-sealed-secret-rotation"
SS_VERSION="v0.26.0"

ctx=$(kubectl config current-context 2>/dev/null || echo "none")
if [ "$ctx" != "kind-dojo" ]; then
  echo "WARNING: current context is '$ctx', expected 'kind-dojo'."
  echo "         Run: kubectl config use-context kind-dojo"
fi

# ── Namespaces ────────────────────────────────────────────────────────────────
kubectl create namespace "$CONTROLLER_NS" --dry-run=client -o yaml | kubectl apply -f -
kubectl create namespace "$TARGET_NS" --dry-run=client -o yaml | kubectl apply -f -

# ── Install Sealed Secrets controller ────────────────────────────────────────
if ! kubectl get deployment sealed-secrets-controller -n "$CONTROLLER_NS" >/dev/null 2>&1; then
  echo "Installing Sealed Secrets controller ${SS_VERSION}..."
  kubectl apply -n "$CONTROLLER_NS" \
    -f "https://github.com/bitnami-labs/sealed-secrets/releases/download/${SS_VERSION}/controller.yaml"
  echo "Waiting for controller to be ready..."
  kubectl rollout status deployment/sealed-secrets-controller -n "$CONTROLLER_NS" --timeout=120s
else
  echo "Sealed Secrets controller already installed, skipping."
fi

# ── Create work directory with example files ──────────────────────────────────
mkdir -p "$WORK_DIR"

# Write an example Secret manifest (what the learner needs to seal)
cat > "$WORK_DIR/app-credentials-secret.yaml" <<EOF
apiVersion: v1
kind: Secret
metadata:
  name: app-credentials
  namespace: ${TARGET_NS}
type: Opaque
stringData:
  password: dojo-db-pass-changeme
  username: app-user
EOF

echo ""
echo "Setup complete."
echo ""
echo "Sealed Secrets controller is running in: ${CONTROLLER_NS}"
echo "Work directory: ${WORK_DIR}"
echo ""
echo "Files created:"
echo "  ${WORK_DIR}/app-credentials-secret.yaml   <- example Secret to seal"
echo ""
echo "Your mission:"
echo "  1. Install kubeseal CLI (if not installed):"
echo "     macOS: brew install kubeseal"
echo "     Linux: curl -sL https://github.com/bitnami-labs/sealed-secrets/releases/download/${SS_VERSION}/kubeseal-linux-amd64 -o /usr/local/bin/kubeseal && chmod +x /usr/local/bin/kubeseal"
echo ""
echo "  2. Seal the Secret:"
echo "     kubeseal --controller-namespace ${CONTROLLER_NS} --format yaml \\"
echo "       < ${WORK_DIR}/app-credentials-secret.yaml \\"
echo "       > ${WORK_DIR}/app-credentials-sealed.yaml"
echo ""
echo "  3. Apply the SealedSecret to the cluster:"
echo "     kubectl apply -f ${WORK_DIR}/app-credentials-sealed.yaml"
echo ""
echo "  4. Verify the Secret was created:"
echo "     kubectl get secret app-credentials -n ${TARGET_NS}"
echo ""
echo "Then run: bash courses/course-53-argocd-gitops/challenges/05-sealed-secret-rotation/verify.sh"
