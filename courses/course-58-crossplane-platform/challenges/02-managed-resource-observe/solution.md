# Solution — Challenge 02: Object Managed Resource

## Apply the Object

```bash
kubectl apply -f - <<'EOF'
apiVersion: kubernetes.crossplane.io/v1alpha2
kind: Object
metadata:
  name: dojo-app-config
spec:
  providerConfigRef:
    name: in-cluster
  forProvider:
    manifest:
      apiVersion: v1
      kind: ConfigMap
      metadata:
        name: dojo-app-config
        namespace: dojo-crossplane
      data:
        APP_ENV: production
EOF
```

## Wait for Sync

```bash
kubectl get object dojo-app-config -w
# Wait until SYNCED=True (usually < 10 seconds)
```

## Confirm the ConfigMap

```bash
kubectl -n dojo-crossplane get configmap dojo-app-config -o yaml
```

## Run the Verifier

```bash
bash verify.sh
```

## Why This Works

The `Object` controller in provider-kubernetes reads `spec.forProvider.manifest` and applies it to the Kubernetes API using the credentials from the referenced `ProviderConfig`. Because our ProviderConfig uses `InjectedIdentity` with cluster-admin binding, the provider can create resources in any namespace.

The provider runs a continuous observe loop: every ~60 seconds it re-reads the ConfigMap from the API and compares it to `spec.forProvider.manifest`. If they diverge (e.g., someone edits the ConfigMap), the provider re-applies the desired state.
