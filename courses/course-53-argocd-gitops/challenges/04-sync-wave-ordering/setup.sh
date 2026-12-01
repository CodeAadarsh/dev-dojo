#!/usr/bin/env bash
# setup.sh for 04-sync-wave-ordering
# Creates a namespace dojo-wave with a Job (db-migrate) and a Deployment (app)
# that need wave annotations. No ArgoCD Application is used — the learner
# annotates the resources directly.
# Idempotent — safe to re-run.
set -euo pipefail

NS="dojo-wave"

ctx=$(kubectl config current-context 2>/dev/null || echo "none")
if [ "$ctx" != "kind-dojo" ]; then
  echo "WARNING: current context is '$ctx', expected 'kind-dojo'."
  echo "         Run: kubectl config use-context kind-dojo"
fi

# ── Namespace ─────────────────────────────────────────────────────────────────
kubectl create namespace "$NS" --dry-run=client -o yaml | kubectl apply -f -

# ── ConfigMap (wave 0 — no annotation needed, just illustrating the resource) ─
kubectl apply -n "$NS" -f - <<'EOF'
apiVersion: v1
kind: ConfigMap
metadata:
  name: app-config
  namespace: dojo-wave
  labels:
    dojo.io/challenge: "04-sync-wave-ordering"
data:
  DATABASE_URL: "postgres://db:5432/app"
  LOG_LEVEL: "info"
EOF

# ── Deployment (needs wave annotation — must come AFTER db-migrate Job) ───────
kubectl apply -n "$NS" -f - <<'EOF'
apiVersion: apps/v1
kind: Deployment
metadata:
  name: app
  namespace: dojo-wave
  labels:
    dojo.io/challenge: "04-sync-wave-ordering"
spec:
  replicas: 1
  selector:
    matchLabels:
      app: dojo-app
  template:
    metadata:
      labels:
        app: dojo-app
    spec:
      containers:
        - name: app
          image: nginx:1.27.0
          ports:
            - containerPort: 80
          envFrom:
            - configMapRef:
                name: app-config
EOF

# ── Job (needs wave annotation — must run BEFORE the Deployment) ──────────────
kubectl apply -n "$NS" -f - <<'EOF'
apiVersion: batch/v1
kind: Job
metadata:
  name: db-migrate
  namespace: dojo-wave
  labels:
    dojo.io/challenge: "04-sync-wave-ordering"
spec:
  ttlSecondsAfterFinished: 3600
  template:
    spec:
      restartPolicy: Never
      containers:
        - name: migrate
          image: busybox:1.36.1
          command: ["/bin/sh", "-c", "echo 'Running DB migration...' && sleep 2 && echo 'Migration complete'"]
EOF

# ── Service (wave 0 — same as ConfigMap, no annotation needed) ───────────────
kubectl apply -n "$NS" -f - <<'EOF'
apiVersion: v1
kind: Service
metadata:
  name: app-svc
  namespace: dojo-wave
  labels:
    dojo.io/challenge: "04-sync-wave-ordering"
spec:
  selector:
    app: dojo-app
  ports:
    - port: 80
      targetPort: 80
EOF

echo ""
echo "Setup complete. Resources in namespace ${NS}:"
kubectl get all -n "$NS" 2>/dev/null | head -20
echo ""
echo "Current wave annotations (should be empty):"
echo "  Job db-migrate wave: $(kubectl get job db-migrate -n ${NS} -o jsonpath='{.metadata.annotations.argocd\.argoproj\.io/sync-wave}' 2>/dev/null || echo '<none>')"
echo "  Deployment app wave: $(kubectl get deployment app -n ${NS} -o jsonpath='{.metadata.annotations.argocd\.argoproj\.io/sync-wave}' 2>/dev/null || echo '<none>')"
echo "  ConfigMap app-config wave: $(kubectl get cm app-config -n ${NS} -o jsonpath='{.metadata.annotations.argocd\.argoproj\.io/sync-wave}' 2>/dev/null || echo '<none>')"
echo ""
echo "Your mission:"
echo "  1. Annotate the Job 'db-migrate' with sync-wave: -1 (must run BEFORE wave 0)"
echo "  2. Annotate the Deployment 'app' with sync-wave: 1 (must run AFTER wave 0)"
echo "  3. Leave ConfigMap and Service unannotated (wave 0 is the default)"
echo ""
echo "Command: kubectl annotate <kind> <name> -n ${NS} argocd.argoproj.io/sync-wave='<value>'"
echo ""
echo "Then run: bash courses/course-53-argocd-gitops/challenges/04-sync-wave-ordering/verify.sh"
