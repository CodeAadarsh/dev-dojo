# Challenge 07 — Cluster Mesh Global Service

## Scenario

Your organization runs two Kubernetes clusters. You're simulating a Cluster Mesh global service using two separate namespaces on a single cluster (`dojo-mesh-local` and `dojo-mesh-remote`), which is the standard development pattern for Cluster Mesh before having two real clusters.

A global service is a Kubernetes Service annotated with `service.cilium.io/global=true`. Cilium advertises it via the Cluster Mesh API and merges backends from all clusters into one load-balanced pool.

## What You'll Learn

- The `service.cilium.io/global` and `service.cilium.io/shared` annotations
- How Cilium aggregates backends from multiple clusters into a single service entry
- The `service.cilium.io/affinity` annotation for local-first routing

## Setup

```bash
bash setup.sh
```

Setup deploys two backend Deployments in two namespaces to simulate two "clusters". Both have a Service named `mesh-backend` on port 8080.

## Task

1. Annotate the Service in `dojo-mesh-local` namespace with:
   - `service.cilium.io/global: "true"`
   - `service.cilium.io/shared: "true"`

```bash
kubectl annotate service mesh-backend \
  -n dojo-mesh-local \
  service.cilium.io/global=true \
  service.cilium.io/shared=true
```

2. Annotate the Service in `dojo-mesh-remote` namespace with the same annotations.

3. Run `verify.sh`

## Note

In this single-cluster simulation, Cilium does not actually merge backends across namespaces without a real Cluster Mesh setup. The verifier checks that the annotations are correctly set on both services — the production semantics (actual backend merging) require real multi-cluster Cluster Mesh.

The annotation `service.cilium.io/affinity=local` is optional but good practice — add it to prefer local backends and fall back to remote only on failure.
