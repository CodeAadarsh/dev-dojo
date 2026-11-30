# Permission Policy — Restrict Catalog Delete — Solution

## Step 1: Create the ConfigMap

```bash
kubectl apply -f - << 'EOF'
apiVersion: v1
kind: ConfigMap
metadata:
  name: dojo-permission-policy
  namespace: dojo-backstage
  labels:
    dojo.backstage.io/policy: ownership
data:
  policy-registration.txt: "ownership-policy-registered"
EOF
```

Or imperatively:

```bash
kubectl create configmap dojo-permission-policy \
  --namespace dojo-backstage \
  --from-literal=policy-registration.txt=ownership-policy-registered \
  --dry-run=client -o yaml | kubectl apply -f -

kubectl label configmap dojo-permission-policy \
  -n dojo-backstage \
  "dojo.backstage.io/policy=ownership"
```

## Step 2: Patch the Backstage Deployment

```bash
kubectl set env deployment/backstage \
  -n dojo-backstage \
  BACKSTAGE_PERMISSION_POLICY=ownership
```

Or via patch:

```bash
kubectl patch deployment backstage -n dojo-backstage \
  --type=json \
  -p='[{"op":"add","path":"/spec/template/spec/containers/0/env/-","value":{"name":"BACKSTAGE_PERMISSION_POLICY","value":"ownership"}}]'
```

## Verification

```bash
bash verify.sh
```

## Real-World Connection

In a real Backstage deployment, the permission policy would be:

1. **Code**: A TypeScript class implementing `PermissionPolicy` (see Module 06)
2. **Packaged**: As a backend module in a custom plugin
3. **Built into the image**: The custom Backstage Docker image includes the policy module
4. **Configured**: Via `app-config.yaml` permission settings or backend module registration

The ConfigMap approach in this challenge represents the operational metadata that a platform engineer would use to track which policy is active in a given deployment — in a GitOps workflow, this ConfigMap would be in the repo and managed by ArgoCD.

## Why Environment Variables for Policy Config

The `BACKSTAGE_PERMISSION_POLICY` env var is a common pattern for toggling between policy modes (e.g., `open` during migration, `ownership` for production, `strict` for high-security environments). The backend plugin reads this var and loads the appropriate policy class.

**Flag: `KUBE{permission_policy_restricts_catalog_delete}`**
