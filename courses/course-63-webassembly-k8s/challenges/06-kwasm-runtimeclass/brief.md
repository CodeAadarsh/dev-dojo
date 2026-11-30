# KWasm RuntimeClass and Pod Spec

Running WASM workloads in Kubernetes requires two things: a containerd shim on the node (provided by the kwasm-operator) and a RuntimeClass resource that tells the kubelet which shim to use. This challenge has you deploy the operator and create both resources.

## Mission

1. Run `bash setup.sh` — it creates a kind cluster named `dojo-wasm` and installs the kwasm-operator
2. Create a `RuntimeClass` resource named `wasmtime` with handler `wasmtime`
3. Apply the Pod spec manifest at `~/.kube-dojo-work/webassembly-k8s/06-kwasm-runtimeclass/pod-spec.yaml`
4. Run `bash verify.sh`

## Prerequisites

- `kind` installed: `brew install kind`
- `kubectl` configured
- `helm` installed: `brew install helm`

## Step 1: Create the RuntimeClass

```yaml
# runtimeclass.yaml
apiVersion: node.k8s.io/v1
kind: RuntimeClass
metadata:
  name: wasmtime
handler: wasmtime
```

```bash
kubectl apply -f runtimeclass.yaml
```

## Step 2: Write the Pod Spec

Create `~/.kube-dojo-work/webassembly-k8s/06-kwasm-runtimeclass/pod-spec.yaml` with a Pod that:
- Is in the `dojo-wasm` namespace
- Has `name: wasm-hello`
- Uses `runtimeClassName: wasmtime`
- Has at least one container named `hello`

The Pod does not need to actually run successfully — in a standard kind cluster without the WASM shim binaries, the Pod will stay in `ContainerCreating`. What matters is that the Pod spec correctly references the RuntimeClass.

## Step 3: Apply and Verify

```bash
kubectl apply -f ~/.kube-dojo-work/webassembly-k8s/06-kwasm-runtimeclass/pod-spec.yaml
bash verify.sh
```

## Why This Matters

The RuntimeClass resource is the control plane side of WASM on Kubernetes. The kwasm-operator handles the data plane (installing shim binaries on nodes). When a Pod references a RuntimeClass, the kubelet uses the handler name to look up which containerd runtime plugin to invoke. Without the RuntimeClass, `kubectl apply` for a WASM Pod would fail with "RuntimeClass not found."

Understanding this two-piece architecture (RuntimeClass + shim binary) is essential for debugging WASM workloads in production Kubernetes clusters.
