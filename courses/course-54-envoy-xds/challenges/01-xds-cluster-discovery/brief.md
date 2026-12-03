# EDS Dynamic Cluster Discovery

Your team runs Envoy in front of a backend service. The backend Deployment is currently baked into Envoy's static config as a `STATIC` cluster with a hardcoded but unreachable endpoint (`127.0.0.1:1`). When pods restart and get new IPs, a STATIC cluster forces an Envoy restart to pick up the change. The correct fix is EDS (Endpoint Discovery Service): configure the cluster to read endpoint assignments from a file-based snapshot so Envoy can pick up endpoint changes without restarting.

## Context

`setup.sh` will:
- Create the `dojo-envoy` namespace
- Deploy an Envoy pod (`envoyproxy/envoy:v1.30.1`) with a **static** cluster config that intentionally points nowhere (`127.0.0.1:1`)
- Deploy the backend echo-server (`hashicorp/http-echo:0.2.3`)
- Mount a pre-configured `ClusterLoadAssignment` file at `/etc/envoy/eds.yaml` inside the Envoy pod — this file already points `eds_cluster` at the `echo-backend` Service

## Mission

1. Edit the `envoy-config` ConfigMap to change `eds_cluster` from `type: STATIC` to `type: EDS` with an `eds_cluster_config` that uses `path_config_source` pointing at `/etc/envoy/eds.yaml`
2. Remove the existing `load_assignment` block — EDS clusters get endpoints from the discovery file, not static config
3. Apply the updated ConfigMap and restart the Envoy pod
4. Confirm that Envoy's admin `/clusters` endpoint shows `eds_cluster` with at least one healthy endpoint

`verify.sh` reads the `/clusters` admin output and checks for `eds_cluster::` with an endpoint in the `healthy` state.

## Verify

```bash
bash courses/course-54-envoy-xds/challenges/01-xds-cluster-discovery/verify.sh
```

## Why This Matters

Static cluster configs are operational debt: they require a pod restart every time backend IPs change. File-based EDS lets Envoy watch a local file for endpoint updates — when the file changes (e.g., via a ConfigMap update + rollout restart), Envoy reloads its endpoint pool without dropping in-flight requests. In production, the same `ClusterLoadAssignment` proto is pushed over gRPC by a full xDS control plane (Istio, Consul, or a custom go-control-plane server), but file-based EDS teaches the exact same EDS semantics at zero infrastructure cost.
