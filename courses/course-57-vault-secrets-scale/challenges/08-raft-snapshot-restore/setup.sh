#!/usr/bin/env bash
set -euo pipefail

NAMESPACE="dojo-vault"

echo "==> Setting up: Raft Snapshot and Restore (challenge 08)"

kubectl create namespace "$NAMESPACE" --dry-run=client -o yaml | kubectl apply -f -

kubectl apply -f - <<'EOF'
apiVersion: v1
kind: ServiceAccount
metadata:
  name: vault
  namespace: dojo-vault
---
apiVersion: v1
kind: Service
metadata:
  name: vault-primary
  namespace: dojo-vault
spec:
  selector:
    app: vault-primary
  ports:
    - name: api
      port: 8200
      targetPort: 8200
---
apiVersion: apps/v1
kind: Deployment
metadata:
  name: vault-primary
  namespace: dojo-vault
spec:
  replicas: 1
  selector:
    matchLabels:
      app: vault-primary
  template:
    metadata:
      labels:
        app: vault-primary
    spec:
      serviceAccountName: vault
      containers:
        - name: vault
          image: hashicorp/vault:1.16.1
          command:
            - vault
            - server
            - -dev
            - -dev-root-token-id=root
            - -dev-listen-address=0.0.0.0:8200
            - -dev-raft-leader-address=vault-primary.dojo-vault.svc:8200
          ports:
            - containerPort: 8200
          env:
            - name: VAULT_DEV_ROOT_TOKEN_ID
              value: "root"
            - name: VAULT_ADDR
              value: "http://127.0.0.1:8200"
            - name: SKIP_SETCAP
              value: "true"
          readinessProbe:
            httpGet:
              path: /v1/sys/health
              port: 8200
            initialDelaySeconds: 5
            periodSeconds: 5
EOF

echo "[*] Waiting for vault-primary..."
kubectl wait --for=condition=Ready pod -l app=vault-primary -n "$NAMESPACE" --timeout=120s

PRIMARY_POD=$(kubectl get pod -n "$NAMESPACE" -l app=vault-primary \
  -o jsonpath='{.items[0].metadata.name}')

echo "[*] Seeding secrets into vault-primary..."
kubectl exec -n "$NAMESPACE" "$PRIMARY_POD" -- sh -c '
export VAULT_ADDR=http://127.0.0.1:8200
export VAULT_TOKEN=root

vault secrets enable -path=secret kv-v2 2>/dev/null || true

vault kv put secret/dojo/challenge-08 \
  flag="KUBE{raft_snapshot_restored_secrets_intact}"

vault kv put secret/restore-test/database \
  password="restored-successfully" \
  host="postgres.prod.internal" \
  port="5432"

vault kv put secret/restore-test/api \
  key="api-key-from-primary-vault" \
  endpoint="https://api.internal/v2"
'

echo ""
echo "==> Setup complete."
echo ""
echo "    Primary vault pod: $PRIMARY_POD"
echo "    Secrets seeded in vault-primary."
echo ""
echo "    Your tasks:"
echo "    1. Take a snapshot from vault-primary:"
echo "       kubectl exec -n $NAMESPACE $PRIMARY_POD -- \\"
echo "         sh -c 'VAULT_ADDR=http://127.0.0.1:8200 VAULT_TOKEN=root vault operator raft snapshot save /tmp/vault-snap.snap'"
echo ""
echo "    2. Deploy vault-restore (a second Vault pod with label app=vault-restore):"
echo "       Use the same image (hashicorp/vault:1.16.1), dev mode, root token=root"
echo ""
echo "    3. Copy the snapshot from primary to restore pod:"
echo "       kubectl cp $NAMESPACE/$PRIMARY_POD:/tmp/vault-snap.snap ./vault-snap.snap"
echo "       kubectl cp ./vault-snap.snap $NAMESPACE/<restore-pod>:/tmp/vault-snap.snap"
echo ""
echo "    4. Restore the snapshot in vault-restore:"
echo "       kubectl exec -n $NAMESPACE <restore-pod> -- \\"
echo "         sh -c 'VAULT_ADDR=http://127.0.0.1:8200 VAULT_TOKEN=root vault operator raft snapshot restore -force /tmp/vault-snap.snap'"
echo ""
echo "    5. Run verify.sh"
