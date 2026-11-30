# Challenge 01: Kubernetes Auth — Solution

## Step 1: Exec into the Vault Pod

```bash
VAULT_POD=$(kubectl get pod -n dojo-vault -l app=vault -o jsonpath='{.items[0].metadata.name}')
kubectl exec -n dojo-vault "$VAULT_POD" -- sh
```

Inside the pod:

```bash
export VAULT_ADDR=http://127.0.0.1:8200
export VAULT_TOKEN=root
```

## Step 2: Enable the Kubernetes Auth Method

```bash
vault auth enable kubernetes
# Success! Enabled kubernetes auth method at: kubernetes/
```

## Step 3: Configure the Auth Method

```bash
vault write auth/kubernetes/config \
  kubernetes_host="https://kubernetes.default.svc.cluster.local:443" \
  kubernetes_ca_cert=@/var/run/secrets/kubernetes.io/serviceaccount/ca.crt \
  token_reviewer_jwt="$(cat /var/run/secrets/kubernetes.io/serviceaccount/token)"
```

This tells Vault:
- Where the K8s API server is
- What CA cert to verify SA tokens against
- What token to use when calling the TokenReview API

## Step 4: Create the Policy

```bash
vault policy write dojo-reader - <<'POLICY'
path "secret/data/dojo/*" {
  capabilities = ["read"]
}
POLICY
```

## Step 5: Create the Role

```bash
vault write auth/kubernetes/role/dojo-reader \
  bound_service_account_names=dojo-reader \
  bound_service_account_namespaces=dojo-vault \
  policies=dojo-reader \
  ttl=1h
```

## Step 6: Write the Flag Secret

```bash
vault secrets enable -path=secret kv-v2 2>/dev/null || true

vault kv put secret/dojo/challenge-01 \
  flag=KUBE{k8s_auth_jwt_bound_service_account}
```

## Step 7: Verify

```bash
vault read auth/kubernetes/config
# kubernetes_host: https://kubernetes.default.svc.cluster.local:443

vault read auth/kubernetes/role/dojo-reader
# bound_service_account_names: [dojo-reader]

vault kv get -field=flag secret/dojo/challenge-01
# KUBE{k8s_auth_jwt_bound_service_account}
```

Exit the pod and run the verifier:

```bash
exit
bash verify.sh
```

## Why This Works

The Vault pod's own ServiceAccount (`vault`) has the `system:auth-delegator` ClusterRole binding, which grants it permission to call the Kubernetes TokenReview API. When a pod presents its JWT, Vault calls the TokenReview API using the `token_reviewer_jwt` and verifies the JWT is valid and belongs to the claimed namespace/SA combination.

**Flag: `KUBE{k8s_auth_jwt_bound_service_account}`**
