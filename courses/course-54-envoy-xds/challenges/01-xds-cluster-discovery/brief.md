# EDS Dynamic Cluster Discovery

Your team runs Envoy in front of a backend service. The backend Deployment is currently baked into Envoy's static config as a STATIC cluster — every pod IP is hardcoded. When pods restart (which happens multiple times a day during deployments), Envoy keeps the stale IPs and starts sending requests to dead endpoints. The fix is dynamic cluster discovery: an xDS control plane that watches the actual endpoints and pushes updates to Envoy via EDS.

A minimal go-control-plane xDS server has been provided in the work directory. Your job is to wire it up: configure Envoy to use ADS for cluster discovery, write the xDS server's EDS response to point at the backend Service's ClusterIP, and verify that Envoy's `/clusters` admin endpoint shows the EDS-managed cluster with healthy endpoints.

## Context

`setup.sh` will:
- Create the `dojo-envoy` namespace
- Deploy an Envoy pod (`envoyproxy/envoy:v1.30.1`) with a **static** cluster config pointing at a backend echo-server
- Deploy the backend echo-server (`hashicorp/http-echo:latest`)
- Deploy a stub xDS server pod (using `envoyproxy/go-control-plane:latest`) wired to serve EDS
- Create a `ConfigMap` with a skeleton Envoy bootstrap config that points to the xDS server

## Mission

1. Edit the Envoy bootstrap ConfigMap to change the backend cluster from `type: STATIC` to `type: EDS`, referencing the xDS server via `ads: {}` as the config source
2. Apply the updated ConfigMap and restart the Envoy pod
3. The xDS server is pre-configured to serve an EDS assignment for cluster `eds_cluster` pointing at the backend pod IP
4. Confirm that Envoy's admin `/clusters` endpoint shows `eds_cluster` with at least one healthy endpoint

`verify.sh` reads the `/clusters` admin output and checks for `eds_cluster::` with an endpoint in the `HEALTHY` zone.

## Verify

```bash
bash courses/course-54-envoy-xds/challenges/01-xds-cluster-discovery/verify.sh
```

## Why This Matters

Static cluster configs are operational debt: they require a pod restart every time backend IPs change. EDS gives the control plane (or Kubernetes EndpointSlice watch) the ability to push endpoint updates to every Envoy instance in milliseconds — no restart, no dropped connections during the update window.
