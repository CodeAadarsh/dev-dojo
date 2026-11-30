# Solution: KWasm RuntimeClass and Pod Spec

## RuntimeClass Manifest

```yaml
apiVersion: node.k8s.io/v1
kind: RuntimeClass
metadata:
  name: wasmtime
handler: wasmtime
```

```bash
kubectl apply -f - << 'EOF'
apiVersion: node.k8s.io/v1
kind: RuntimeClass
metadata:
  name: wasmtime
handler: wasmtime
EOF
```

The `handler` field must match the runtime handler registered in containerd's config (the KWasm installer uses `wasmtime` as the handler name for the Wasmtime shim).

## Pod Spec

```yaml
# pod-spec.yaml
apiVersion: v1
kind: Pod
metadata:
  name: wasm-hello
  namespace: dojo-wasm
spec:
  runtimeClassName: wasmtime
  containers:
    - name: hello
      image: busybox:1.36
      command: ["sh", "-c", "echo hello from wasm pod; sleep 3600"]
  restartPolicy: Never
```

```bash
kubectl apply -f ~/.kube-dojo-work/webassembly-k8s/06-kwasm-runtimeclass/pod-spec.yaml
```

## Why the Pod Stays in ContainerCreating

In a standard kind cluster (without the WASM shim binaries actually installed on the node), the Pod will stay in `ContainerCreating` or fail with a shim error. That is expected — the KWasm installer Job needs to complete and patch containerd's config before WASM Pods can actually run. The challenge only checks that the RuntimeClass and Pod spec are correctly configured, not that the Pod runs.

In a production setup:
1. The KWasm installer Job runs on each labeled node
2. It copies shim binaries and patches `/etc/containerd/config.toml`
3. Containerd reloads its config
4. The Pod transitions to `Running`

## Checking KWasm Operator Status

```bash
# Check the operator is running
kubectl get pods -n kwasm

# Check the provisioner job on the node
kubectl get jobs -n kwasm

# View provisioner logs
kubectl logs -n kwasm job/<node>-provision-kwasm
```
