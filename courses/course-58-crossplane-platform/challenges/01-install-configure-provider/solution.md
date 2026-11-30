# Solution — Challenge 01: Install provider-kubernetes and Configure ProviderConfig

## Step 1: Verify Crossplane is Running

```bash
kubectl -n crossplane-system get pods
# Should show crossplane and crossplane-rbac-manager pods Running
```

## Step 2: Create the DeploymentRuntimeConfig

```bash
kubectl apply -f - <<'EOF'
apiVersion: pkg.crossplane.io/v1beta1
kind: DeploymentRuntimeConfig
metadata:
  name: provider-kubernetes-config
spec:
  serviceAccountTemplate:
    metadata:
      name: provider-kubernetes
EOF
```

## Step 3: Create the ClusterRoleBinding

```bash
kubectl apply -f - <<'EOF'
apiVersion: rbac.authorization.k8s.io/v1
kind: ClusterRoleBinding
metadata:
  name: provider-kubernetes-admin
roleRef:
  apiGroup: rbac.authorization.k8s.io
  kind: ClusterRole
  name: cluster-admin
subjects:
  - kind: ServiceAccount
    name: provider-kubernetes
    namespace: crossplane-system
EOF
```

## Step 4: Install the Provider

```bash
kubectl apply -f - <<'EOF'
apiVersion: pkg.crossplane.io/v1
kind: Provider
metadata:
  name: provider-kubernetes
spec:
  package: xpkg.upbound.io/crossplane-contrib/provider-kubernetes:v0.14.1
  runtimeConfigRef:
    name: provider-kubernetes-config
EOF
```

## Step 5: Wait for the Provider to be Healthy

```bash
kubectl get provider provider-kubernetes -w
# Wait until INSTALLED=True and HEALTHY=True
# This typically takes 60–120 seconds for the image pull and pod startup
```

## Step 6: Create the ProviderConfig

```bash
kubectl apply -f - <<'EOF'
apiVersion: kubernetes.crossplane.io/v1alpha1
kind: ProviderConfig
metadata:
  name: in-cluster
spec:
  credentials:
    source: InjectedIdentity
EOF
```

## Step 7: Run the Verifier

```bash
bash verify.sh
```

## Why This Works

- `InjectedIdentity` tells the provider to use the Kubernetes ServiceAccount token automatically mounted in its pod at `/var/run/secrets/kubernetes.io/serviceaccount/token`.
- The `ClusterRoleBinding` grants that ServiceAccount `cluster-admin`, allowing it to create/update/delete any resource the platform needs.
- The `DeploymentRuntimeConfig` controls the name of the SA so our `ClusterRoleBinding` target matches.
