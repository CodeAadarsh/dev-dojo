# Challenge 08: Raft Snapshot and Restore — Solution

## Step 1: Take a Snapshot from vault-primary

```bash
PRIMARY_POD=$(kubectl get pod -n dojo-vault -l app=vault-primary \
  -o jsonpath='{.items[0].metadata.name}')

kubectl exec -n dojo-vault "$PRIMARY_POD" -- \
  sh -c 'VAULT_ADDR=http://127.0.0.1:8200 VAULT_TOKEN=root \
    vault operator raft snapshot save /tmp/vault-snap.snap'
# Success! vault-snap.snap written.
```

## Step 2: Copy Snapshot to Workstation

```bash
kubectl cp dojo-vault/"$PRIMARY_POD":/tmp/vault-snap.snap ./vault-snap.snap
ls -lh vault-snap.snap
# -rw-r--r-- 1 user user 128K Nov 25 12:00 vault-snap.snap
```

## Step 3: Deploy vault-restore

```yaml
apiVersion: apps/v1
kind: Deployment
metadata:
  name: vault-restore
  namespace: dojo-vault
spec:
  replicas: 1
  selector:
    matchLabels:
      app: vault-restore
  template:
    metadata:
      labels:
        app: vault-restore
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
          ports:
            - containerPort: 8200
          env:
            - name: VAULT_DEV_ROOT_TOKEN_ID
              value: "root"
            - name: VAULT_ADDR
              value: "http://127.0.0.1:8200"
            - name: SKIP_SETCAP
              value: "true"
```

```bash
kubectl apply -f vault-restore.yaml
kubectl wait --for=condition=Ready pod -l app=vault-restore -n dojo-vault --timeout=120s

RESTORE_POD=$(kubectl get pod -n dojo-vault -l app=vault-restore \
  -o jsonpath='{.items[0].metadata.name}')
```

## Step 4: Copy Snapshot into restore Pod

```bash
kubectl cp vault-snap.snap dojo-vault/"$RESTORE_POD":/tmp/vault-snap.snap
```

## Step 5: Restore the Snapshot

```bash
kubectl exec -n dojo-vault "$RESTORE_POD" -- \
  sh -c 'VAULT_ADDR=http://127.0.0.1:8200 VAULT_TOKEN=root \
    vault operator raft snapshot restore -force /tmp/vault-snap.snap'
# Success! Snapshot restored.
```

## Step 6: Verify Secrets in Restored Vault

```bash
kubectl exec -n dojo-vault "$RESTORE_POD" -- \
  sh -c 'VAULT_ADDR=http://127.0.0.1:8200 VAULT_TOKEN=root \
    vault kv get -field=flag secret/dojo/challenge-08'
# KUBE{raft_snapshot_restored_secrets_intact}

kubectl exec -n dojo-vault "$RESTORE_POD" -- \
  sh -c 'VAULT_ADDR=http://127.0.0.1:8200 VAULT_TOKEN=root \
    vault kv get -field=password secret/restore-test/database'
# restored-successfully
```

**Flag: `KUBE{raft_snapshot_restored_secrets_intact}`**

---

## Why This Works in Dev Mode

In dev mode, Vault uses an in-memory storage backend with an ephemeral barrier key. The barrier key and the root token are entirely separate: the root token (`root`) is an authentication credential for the Vault API, while the barrier key is the AES-256 key that encrypts data at rest. Two dev instances started with `-dev-root-token-id=root` share compatible internal state (same root token, dev-mode in-memory barrier), so snapshot restore works in this lab.

In production Raft mode:
- Snapshot contains only ciphertext
- The unseal key shares from the original cluster are needed to unseal the restored Vault
- If you lose the unseal keys, the snapshot is useless (all data is encrypted, barrier key is gone)
- This is why storing unseal keys offline (HSM, sealed envelope) is critical

## Production Snapshot Strategy

```bash
# Automated hourly snapshot via K8s CronJob
kubectl apply -f - <<'EOF'
apiVersion: batch/v1
kind: CronJob
metadata:
  name: vault-snapshot
  namespace: dojo-vault
spec:
  schedule: "0 * * * *"
  jobTemplate:
    spec:
      template:
        spec:
          serviceAccountName: vault
          restartPolicy: OnFailure
          containers:
            - name: snapshot
              image: hashicorp/vault:1.16.1
              env:
                - name: VAULT_ADDR
                  value: http://vault-primary.dojo-vault.svc:8200
                - name: VAULT_TOKEN
                  valueFrom:
                    secretKeyRef:
                      name: vault-operator-token
                      key: token
              command:
                - sh
                - -c
                - vault operator raft snapshot save /tmp/snap.snap
                  && aws s3 cp /tmp/snap.snap s3://my-vault-backups/$(date +%Y%m%d-%H%M%S).snap
EOF
```
