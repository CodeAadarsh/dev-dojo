# KWasm Operator: Running WASM Workloads in Kubernetes

> **Module 06 · Course 63** — The KWasm operator provisions WASM-capable nodes in a Kubernetes cluster by installing containerd shims. This module covers the architecture, the RuntimeClass resource, running WASM Pods alongside containers, and the OCI artifact model for WASM workloads.

---

## Why WASM in Kubernetes Needs Special Infrastructure

A standard Kubernetes node runs containers via the OCI runtime interface: kubelet → containerd → `runc` (or `crun`). To run a WASM module as a Pod, you need a *containerd shim* that speaks the same interface as `runc` but executes WASM instead of a Linux process:

```
Standard container:   kubelet → containerd → runc → Linux process
WASM workload:        kubelet → containerd → containerd-shim-wasmtime → Wasmtime → .wasm
```

The shim is what KWasm installs. Without it, the node cannot run WASM Pods.

---

## KWasm Operator Architecture

```
┌──────────────────────────────────────────────────────────────┐
│  Kubernetes Control Plane                                    │
│  kwasm-operator (Deployment, kwasm-system namespace)         │
│       │ watches Node objects with kwasm.sh/kwasm=true label  │
│       │ creates Job per Node to install shim binaries        │
└──────────────────────────────────────────────────────────────┘
              │
              ▼
┌────────────────────────────────────────┐
│  Node (DaemonSet-style installer Job)  │
│  mounts /usr/local/bin on host         │
│  copies shim binaries:                 │
│    containerd-shim-wasmtime-v1         │
│    containerd-shim-wasmedge-v1         │
│    containerd-shim-spin-v2             │
│  patches /etc/containerd/config.toml   │
│  restarts containerd                   │
└────────────────────────────────────────┘
```

The installer Job runs a privileged container on each labeled node, copies shim binaries to the host `/usr/local/bin`, adds runtime configuration to containerd's `config.toml`, and signals containerd to reload.

---

## Installing KWasm with Helm

```bash
# Add the KWasm Helm repo
helm repo add kwasm http://kwasm.sh/kwasm-operator/
helm repo update

# Install the operator
helm install -n kwasm \
  --create-namespace \
  kwasm-operator kwasm.sh/kwasm-operator \
  --version 0.2.3

# Label the node(s) to provision
kubectl annotate node <node-name> kwasm.sh/kwasm=true
```

After labeling, the operator creates a Job on that node. Watch it:
```bash
kubectl get jobs -n kwasm
kubectl logs -n kwasm job/<node-name>-provision-kwasm
```

When the Job completes, the node is WASM-capable.

---

## RuntimeClass

`RuntimeClass` is a standard Kubernetes resource that lets a Pod specify which container runtime to use. Without RuntimeClass, all Pods use the cluster's default runtime (usually runc).

```yaml
apiVersion: node.k8s.io/v1
kind: RuntimeClass
metadata:
  name: wasmtime
handler: wasmtime
```

- `metadata.name`: how Pods reference this class
- `handler`: matches the containerd shim handler name registered in containerd's config

After KWasm installs the shims, it also creates RuntimeClass objects:

```bash
kubectl get runtimeclass
# NAME           HANDLER          AGE
# wasmtime       wasmtime         5m
# wasmedge       wasmedge         5m
# spin           spin             5m
```

---

## Running a WASM Pod

A Pod spec using a RuntimeClass:

```yaml
apiVersion: v1
kind: Pod
metadata:
  name: hello-wasm
  namespace: default
spec:
  runtimeClassName: wasmtime
  containers:
    - name: hello
      image: ghcr.io/bytecodealliance/wasmtime-container-example:latest
      command: ["/hello.wasm"]
      resources:
        limits:
          memory: "32Mi"
          cpu: "100m"
```

Key points:
- `spec.runtimeClassName: wasmtime` — tells containerd to use the wasmtime shim
- The `image` is an OCI artifact containing the `.wasm` file
- `command` names the wasm file inside the OCI artifact
- `resources.limits` apply to the WASM process via cgroups (the shim runs in a cgroup)

---

## OCI Artifacts for WASM

WASM workloads use OCI artifacts, not standard container images. An OCI artifact:
- Has no filesystem layers (no squashfs, no tar gzip)
- Contains the `.wasm` file(s) as blobs with WASM-specific media types
- Is pushed/pulled via the standard OCI registry protocol

Build and push:
```bash
# Using wasm-pack + oras
oras push ghcr.io/my-org/my-app:v1.0 \
  --config /dev/null:application/vnd.oci.image.config.v1+json \
  my-app.wasm:application/wasm

# Using Spin CLI (packages spin.toml + wasm)
spin registry push ghcr.io/my-org/spin-app:v1.0
```

Pull and inspect:
```bash
oras pull ghcr.io/my-org/my-app:v1.0
wasm-objdump -h my-app.wasm
```

---

## Containerd Shim Configuration

The KWasm installer adds entries to `/etc/containerd/config.toml`:

```toml
[plugins."io.containerd.grpc.v1.cri".containerd.runtimes.wasmtime]
  runtime_type = "io.containerd.wasmtime.v1"
  
[plugins."io.containerd.grpc.v1.cri".containerd.runtimes.wasmedge]
  runtime_type = "io.containerd.wasmedge.v1"

[plugins."io.containerd.grpc.v1.cri".containerd.runtimes.spin]
  runtime_type = "io.containerd.spin.v2"
```

Each `runtime_type` maps to a shim binary in `/usr/local/bin`. When containerd schedules a container with that runtime handler, it forks the shim, which then runs the WASM module.

---

## kind Cluster with WASM Support

For local development, kind (Kubernetes in Docker) can be configured with WASM shims:

```yaml
# kind-config.yaml
kind: Cluster
apiVersion: kind.x-k8s.io/v1alpha4
nodes:
  - role: control-plane
    image: ghcr.io/spinkube/containerd-shim-spin/node:v0.17.0
    extraMounts:
      - hostPath: /dev/null
        containerPath: /var/lib/kwasm/runtime
```

SpinKube publishes kind-compatible node images that have the spin shim pre-installed. No KWasm Job needed in this case — the shim is already in the image.

For Wasmtime-only:
```bash
kind create cluster --name wasm-dojo
# Then install kwasm-operator and annotate the node
kubectl annotate node wasm-dojo-control-plane kwasm.sh/kwasm=true
```

---

## Running WASM and Containers Side-by-Side

WASM Pods and container Pods coexist on the same node. They share:
- Networking (same CNI; WASM Pods get IP addresses like any Pod)
- Kubernetes scheduling (nodeSelector, affinity, taints/tolerations work normally)
- Secrets and ConfigMaps (injected via env vars or volume mounts)

They do NOT share:
- The runtime: WASM Pods go through the WASM shim; container Pods go through runc
- The filesystem model: WASM Pods have no container overlay FS

Practical implication: a Service can route traffic to both WASM Pods and container Pods in the same EndpointSlice, with no special configuration.

---

## Resource Constraints

WASM modules run in cgroups managed by the containerd shim. Standard resource limits apply:

```yaml
resources:
  requests:
    memory: "4Mi"
    cpu: "10m"
  limits:
    memory: "32Mi"
    cpu: "200m"
```

WASM modules typically use far less memory than containers — a simple HTTP handler may use under 10 MB including the runtime overhead. This matters for bin packing: more WASM Pods per node.

---

## Troubleshooting

| Symptom | Cause | Fix |
|---------|-------|-----|
| Pod stuck `ContainerCreating` | RuntimeClass handler not found in containerd | Check containerd config was patched; restart containerd |
| `Error: failed to create shim task` | Shim binary not in `/usr/local/bin` | Re-run KWasm provisioner Job |
| Pod `Error` with `invalid ELF` | Image contains Linux binary, not WASM | Check OCI artifact media type |
| Pod `Error` with `magic bytes mismatch` | Corrupted `.wasm` or wrong file | Verify with `wasm-validate`; re-push OCI artifact |
| `RuntimeClass not found` | KWasm Job finished but didn't create RuntimeClass | Check KWasm operator logs; manually create RuntimeClass |

---

## Key Takeaways

1. KWasm installs containerd shims on nodes; without them, `runtimeClassName: wasmtime` fails.
2. `RuntimeClass` is the Kubernetes resource that links a Pod to a specific shim handler.
3. WASM and container Pods coexist on the same node and share CNI networking.
4. OCI artifacts for WASM contain `.wasm` blobs, not filesystem layers — this is what makes them so small.
5. Memory limits via cgroups still apply; WASM modules typically need far less than containers.
6. For local testing, kind node images with pre-installed shims skip the KWasm provisioner entirely.

---

## Debugging KWasm and WASM Pod Failures

WASM pods have distinct failure modes compared to containers — most failures happen at the runtime layer, before the application starts.

| Symptom | Likely cause | Fix |
|---------|-------------|-----|
| Pod stuck `ContainerCreating` indefinitely | RuntimeClass handler not found in containerd's config | Check `/etc/containerd/config.toml` on the node for the `wasmtime` runtime entry; restart containerd if missing |
| `Error: failed to create shim task` | Shim binary not in `/usr/local/bin` on the node | Re-run the KWasm provisioner: `kubectl annotate node <name> kwasm.sh/kwasm=true --overwrite` |
| `RuntimeClass not found` when applying a Pod | KWasm operator installed but RuntimeClass resources were not created | Check KWasm operator logs: `kubectl logs -n kwasm deploy/kwasm-operator`; manually create RuntimeClass if needed |
| Pod errors with `invalid magic number` | OCI artifact contains a Linux ELF binary, not a WASM module | Rebuild with `--target wasm32-wasip1`; verify the artifact media type with `oras manifest fetch` |
| KWasm provisioner Job fails with `permission denied` | Node does not allow privileged DaemonSet-style Jobs | Check the KWasm `install` Job's service account and add necessary node-level permissions |
| WASM Pod gets an IP but cannot connect to other services | CNI not configured for the RuntimeClass, or a NetworkPolicy blocks egress | Verify the RuntimeClass does not disable CNI; check for NetworkPolicy rules |
| `oras pull` works but `kubectl run` fails to pull the OCI artifact | Registry credentials missing from the Pod spec | Add `imagePullSecrets` to the Pod spec or the ServiceAccount |
| kind WASM node fails: `no such runtime handler: spin` | Using a standard kind node image instead of the SpinKube node image | Use `ghcr.io/spinkube/containerd-shim-spin/node:v0.17.0` as the kind node image |

### Diagnose each

```bash
# Check which shims are installed on a node
kubectl debug node/<node-name> -it --image=busybox -- ls /usr/local/bin | grep shim

# Check containerd config for runtime entries
kubectl debug node/<node-name> -it --image=busybox -- cat /etc/containerd/config.toml

# Check KWasm provisioner job status and logs
kubectl get jobs -n kwasm
kubectl logs -n kwasm job/<node-name>-provision-kwasm

# Check available RuntimeClasses
kubectl get runtimeclass
```

---

## Checkpoint

You're ready for the next module when you can, without looking anything up:

1. Explain the full call chain from `kubectl apply -f pod.yaml` to the WASM module executing — name each component: kubelet, containerd, shim, and runtime.
2. What does the KWasm provisioner Job actually do on a node — what files does it install and what config does it modify?
3. What is the `RuntimeClass` resource: which field in the Pod spec references it, and which field in the RuntimeClass links it to a containerd shim handler?
4. Describe two ways to run WASM Pods in a local kind cluster, and state which one requires the KWasm operator.
5. Can a WASM Pod and a container Pod share a Kubernetes Service and be in the same EndpointSlice? What do they share and what do they not share?
6. How are `resources.requests` and `resources.limits` enforced for WASM Pods — what mechanism applies them?
7. Explain what an OCI artifact for WASM contains and how it differs from a standard OCI container image with filesystem layers.
8. What must you do if the KWasm provisioner runs but the WASM Pod still fails with `failed to create shim task`?

➡ Next: Module 07 — WASM vs Containers: Startup Time, Memory, Isolation, and Use Cases
