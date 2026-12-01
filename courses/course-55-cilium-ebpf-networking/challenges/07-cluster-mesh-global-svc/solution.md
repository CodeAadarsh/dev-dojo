# Solution — Cluster Mesh Global Service

## Explanation

Cilium Cluster Mesh uses Service annotations to designate services as global (participating in cross-cluster load balancing):

- `service.cilium.io/global=true` — this service is a global service; Cilium advertises its backends to other clusters
- `service.cilium.io/shared=true` — make this service's backends available to other clusters in the mesh
- `service.cilium.io/affinity=local` — prefer local cluster backends, fall back to remote if none healthy

Without `shared=true`, the service is globally reachable but doesn't export its backends. Without `global=true`, the service is namespace-local only.

## Annotating Both Services

```bash
# Local "cluster" namespace
kubectl annotate service mesh-backend \
  -n dojo-mesh-local \
  service.cilium.io/global=true \
  service.cilium.io/shared=true

# Remote "cluster" namespace
kubectl annotate service mesh-backend \
  -n dojo-mesh-remote \
  service.cilium.io/global=true \
  service.cilium.io/shared=true

# Optional: add affinity for local-first routing
kubectl annotate service mesh-backend \
  -n dojo-mesh-local \
  service.cilium.io/affinity=local
```

## Verify Annotations

```bash
kubectl get service mesh-backend -n dojo-mesh-local -o yaml | grep -A5 annotations
# Should show:
# annotations:
#   service.cilium.io/global: "true"
#   service.cilium.io/shared: "true"
```

## Production Cluster Mesh Behavior

In a real two-cluster setup with Cluster Mesh enabled:

```bash
# After cilium clustermesh connect --source-context cluster-a --destination-context cluster-b

# Check merged service backends
kubectl -n kube-system exec ds/cilium -- cilium service list | grep mesh-backend
# 10.96.100.1:8080  local backends: 2  +  remote backends (cluster-b): 2  = 4 total

# Hubble shows cross-cluster flow
hubble observe --namespace dojo-mesh-local --output json | \
  grep '"cluster":"remote"'
```

## EndpointSlices and Cluster Mesh

Cilium Cluster Mesh works by syncing `CiliumEndpoint` CRs (not EndpointSlices) across clusters via the clustermesh-apiserver. The standard Kubernetes EndpointSlice controller creates slices only for local backends. Cilium's BPF service map is updated separately with remote endpoint data.

```bash
# Check what's in Cilium's service map (not EndpointSlice)
kubectl -n kube-system exec ds/cilium -- cilium service list
kubectl -n kube-system exec ds/cilium -- cilium bpf lb list
```
