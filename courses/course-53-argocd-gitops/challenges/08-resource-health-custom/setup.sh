#!/usr/bin/env bash
# setup.sh for 08-resource-health-custom
# Creates the DojoApp CRD and deploys DojoApp instances with different
# .status.phase values. Requires ArgoCD in dojo-argocd.
# Idempotent — safe to re-run.
set -euo pipefail

NS="dojo-argocd"
APP_NS="dojo-apps"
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

# ── 2. Create dojo-apps namespace ─────────────────────────────────────────────
kubectl create namespace "$APP_NS" --dry-run=client -o yaml | kubectl apply -f -

# ── 3. Create the DojoApp CRD ─────────────────────────────────────────────────
kubectl apply -f - <<'EOF'
apiVersion: apiextensions.k8s.io/v1
kind: CustomResourceDefinition
metadata:
  name: dojoapps.dojo.io
spec:
  group: dojo.io
  names:
    kind: DojoApp
    listKind: DojoAppList
    plural: dojoapps
    singular: dojoapp
    shortNames:
      - da
  scope: Namespaced
  versions:
    - name: v1
      served: true
      storage: true
      schema:
        openAPIV3Schema:
          type: object
          properties:
            spec:
              type: object
              properties:
                image:
                  type: string
                replicas:
                  type: integer
                  minimum: 1
                  maximum: 20
            status:
              type: object
              properties:
                phase:
                  type: string
                  enum: [Pending, Running, Failed, Degraded, Succeeded]
                message:
                  type: string
                readyReplicas:
                  type: integer
      subresources:
        status: {}
      additionalPrinterColumns:
        - name: Phase
          type: string
          jsonPath: .status.phase
        - name: Age
          type: date
          jsonPath: .metadata.creationTimestamp
EOF

# ── 4. Create DojoApp instances with various phases ───────────────────────────
kubectl apply -n "$APP_NS" -f - <<'EOF'
apiVersion: dojo.io/v1
kind: DojoApp
metadata:
  name: app-running
  namespace: dojo-apps
spec:
  image: nginx:1.27.0
  replicas: 2
---
apiVersion: dojo.io/v1
kind: DojoApp
metadata:
  name: app-failed
  namespace: dojo-apps
spec:
  image: nginx:1.27.0
  replicas: 1
---
apiVersion: dojo.io/v1
kind: DojoApp
metadata:
  name: app-degraded
  namespace: dojo-apps
spec:
  image: nginx:1.27.0
  replicas: 3
EOF

# ── 5. Set status on each DojoApp (simulating a controller) ──────────────────
kubectl patch dojoapp app-running -n "$APP_NS" --type merge \
  --subresource=status \
  -p '{"status":{"phase":"Running","message":"All replicas healthy","readyReplicas":2}}' 2>/dev/null || \
  kubectl patch dojoapp app-running -n "$APP_NS" --type merge \
  -p '{"status":{"phase":"Running","message":"All replicas healthy","readyReplicas":2}}'

kubectl patch dojoapp app-failed -n "$APP_NS" --type merge \
  --subresource=status \
  -p '{"status":{"phase":"Failed","message":"Image pull backoff","readyReplicas":0}}' 2>/dev/null || \
  kubectl patch dojoapp app-failed -n "$APP_NS" --type merge \
  -p '{"status":{"phase":"Failed","message":"Image pull backoff","readyReplicas":0}}'

kubectl patch dojoapp app-degraded -n "$APP_NS" --type merge \
  --subresource=status \
  -p '{"status":{"phase":"Degraded","message":"1 of 3 replicas running","readyReplicas":1}}' 2>/dev/null || \
  kubectl patch dojoapp app-degraded -n "$APP_NS" --type merge \
  -p '{"status":{"phase":"Degraded","message":"1 of 3 replicas running","readyReplicas":1}}'

echo ""
echo "Setup complete."
echo ""
echo "DojoApp CRD created. Instances in ${APP_NS}:"
kubectl get dojoapps -n "$APP_NS" 2>/dev/null || echo "  (CRD may still be establishing)"
echo ""
echo "Without a custom health check, ArgoCD reports all DojoApps as 'Healthy' by default."
echo ""
echo "Your mission: Write a Lua health check for the DojoApp CRD and add it to argocd-cm."
echo ""
echo "The argocd-cm key to add:"
echo "  resource.customizations.health.dojo.io_DojoApp: |"
echo "    <your Lua script here>"
echo ""
echo "Phase → Health status mapping to implement:"
echo "  Running   → Healthy"
echo "  Pending   → Progressing"
echo "  Degraded  → Degraded"
echo "  Failed    → Degraded"
echo "  (missing) → Progressing"
echo ""
echo "Command: kubectl edit cm argocd-cm -n ${NS}"
echo ""
echo "Then run: bash courses/course-53-argocd-gitops/challenges/08-resource-health-custom/verify.sh"
