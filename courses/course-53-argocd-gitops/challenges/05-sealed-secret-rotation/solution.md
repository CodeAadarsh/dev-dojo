# Solution — Sealed Secret Rotation

## Full Walkthrough

```bash
WORK="$HOME/.kube-dojo-work/course-53/05-sealed-secret-rotation"

# 1. Seal the example Secret
kubeseal --controller-namespace dojo-sealed-secrets \
         --format yaml \
         < "$WORK/app-credentials-secret.yaml" \
         > "$WORK/app-credentials-sealed.yaml"

# 2. Apply the SealedSecret
kubectl apply -f "$WORK/app-credentials-sealed.yaml"

# 3. Wait for decryption (usually < 5 seconds)
sleep 3

# 4. Confirm the Secret was created
kubectl get secret app-credentials -n dojo-argocd -o jsonpath='{.data.password}' | base64 -d
# Expected: dojo-db-pass-changeme
```

## What kubeseal Does Internally

1. Fetches the controller's public certificate: `GET /v1/cert.pem` on the controller Service
2. Encrypts each `stringData` / `data` field with RSA-OAEP (SHA-256) using the public key
3. Includes namespace + Secret name as Associated Authenticated Data (AAD) — prevents the ciphertext from being applied to a different namespace/name
4. Outputs the `SealedSecret` YAML with encrypted values

## What the Controller Does

1. Watches `SealedSecret` resources cluster-wide
2. For each new/changed `SealedSecret`, decrypts each field using the RSA private key
3. Creates or updates the corresponding Kubernetes `Secret` in the same namespace
4. Owns the Secret lifecycle — if you delete the SealedSecret, the controller deletes the Secret

## Rotation Pattern

When you need to rotate the password:
```bash
# 1. Generate a new Secret YAML with the new password
kubectl create secret generic app-credentials \
  --from-literal=password=new-secure-password \
  --from-literal=username=app-user \
  --namespace=dojo-argocd \
  --dry-run=client -o yaml > /tmp/new-secret.yaml

# 2. Seal the new Secret
kubeseal --controller-namespace dojo-sealed-secrets --format yaml \
  < /tmp/new-secret.yaml > sealed-credentials-v2.yaml

# 3. Commit sealed-credentials-v2.yaml to Git
# 4. Apply it (or ArgoCD syncs it)
kubectl apply -f sealed-credentials-v2.yaml
# → Controller updates the Secret with the new decrypted value
```

The old SealedSecret in git history is harmless — the new password is different and the old ciphertext is for the old value.

## Why Not Just Use kubectl create secret

A `kubectl create secret` with no corresponding SealedSecret or ExternalSecret in Git means:
- On cluster rebuild, the Secret does not exist → app crashes
- No GitOps for the secret lifecycle
- The secret value is tracked nowhere (no audit trail)

With SealedSecrets, the ciphertext in Git IS the source of truth. Cluster rebuild → apply the SealedSecret → controller decrypts → Secret exists. Fully automated, fully GitOps.
