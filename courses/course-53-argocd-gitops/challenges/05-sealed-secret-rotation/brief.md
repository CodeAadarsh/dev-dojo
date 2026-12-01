# Sealed Secret Rotation

A developer committed a database password to a private GitHub repo six months ago. The repo was later made public for open-sourcing (a common accident). The password is now in the git history and must be rotated. Going forward, secrets cannot be stored in Git — but the team still wants GitOps for everything, including secrets management.

Sealed Secrets solve this: instead of a plaintext `Secret` YAML, you commit an encrypted `SealedSecret` YAML. The ciphertext is safe to store in Git — only the Sealed Secrets controller in your cluster holds the private key that can decrypt it. Even if an attacker gets the git history, they get RSA-OAEP ciphertext that is useless without the cluster's private key.

## Context

`setup.sh` has:
1. Installed the Sealed Secrets controller (`v0.26.0`) in `dojo-sealed-secrets` namespace
2. Created a work directory at `~/.kube-dojo-work/course-53/05-sealed-secret-rotation/`
3. Written an example Secret YAML at `app-credentials-secret.yaml`

## Mission

1. Install the `kubeseal` CLI (if not already installed)
2. Seal the example Secret to produce a `SealedSecret` YAML
3. Apply the `SealedSecret` to the cluster
4. Confirm the controller decrypted it into a Kubernetes `Secret` in `dojo-argocd`

| Check | Expected |
|-------|---------|
| `sealed-secrets-controller` Deployment | Running in `dojo-sealed-secrets` |
| `SealedSecret/app-credentials` | Exists in `dojo-argocd` |
| `Secret/app-credentials` | Exists in `dojo-argocd` with `password` key |

## Install kubeseal

```bash
# macOS
brew install kubeseal

# Linux (amd64)
KUBESEAL_VERSION="v0.26.0"
curl -sL "https://github.com/bitnami-labs/sealed-secrets/releases/download/${KUBESEAL_VERSION}/kubeseal-0.26.0-linux-amd64.tar.gz" \
  | tar xz kubeseal
sudo install -m 755 kubeseal /usr/local/bin/kubeseal

# Verify
kubeseal --version
```

## Seal the Secret

```bash
WORK="$HOME/.kube-dojo-work/course-53/05-sealed-secret-rotation"

# Seal it
kubeseal --controller-namespace dojo-sealed-secrets \
         --format yaml \
         < "$WORK/app-credentials-secret.yaml" \
         > "$WORK/app-credentials-sealed.yaml"

# Inspect the result — this is SAFE to commit to git
cat "$WORK/app-credentials-sealed.yaml"
```

The output `SealedSecret` looks like:
```yaml
apiVersion: bitnami.com/v1alpha1
kind: SealedSecret
metadata:
  name: app-credentials
  namespace: dojo-argocd
spec:
  encryptedData:
    password: AgBy3i4OJSWKz...   # RSA-OAEP encrypted ciphertext
    username: AgB7x9pQmN...
  template:
    metadata:
      name: app-credentials
      namespace: dojo-argocd
```

## Apply and Verify

```bash
# Apply the SealedSecret
kubectl apply -f "$WORK/app-credentials-sealed.yaml"

# Check the controller decrypted it (may take a few seconds)
kubectl get sealedsecret app-credentials -n dojo-argocd
kubectl get secret app-credentials -n dojo-argocd

# Read the decrypted value (proves the controller worked)
kubectl get secret app-credentials -n dojo-argocd \
  -o jsonpath='{.data.password}' | base64 -d
```

## Understanding Namespace Scoping

By default, a SealedSecret sealed for namespace `dojo-argocd` can ONLY be decrypted in `dojo-argocd`. Applying it to `default` will fail — even if the controller is the same. This is a security feature: stolen SealedSecrets cannot be replayed to other namespaces.

To seal for a different namespace:
```bash
kubeseal --controller-namespace dojo-sealed-secrets \
         --scope namespace-wide \  # or cluster-wide
         --format yaml < secret.yaml > sealed.yaml
```

## Verify

```bash
bash courses/course-53-argocd-gitops/challenges/05-sealed-secret-rotation/verify.sh
```
