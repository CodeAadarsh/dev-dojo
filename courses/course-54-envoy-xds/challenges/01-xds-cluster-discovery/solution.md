# Solution: EDS Dynamic Cluster Discovery

## Root Cause

The `eds_cluster` in the ConfigMap was set to `type: STATIC` with a hardcoded endpoint. Static clusters require a pod restart every time the backend IPs change. Converting to EDS lets the control plane push endpoint updates dynamically.

## Steps

### 1. Edit the ConfigMap

```bash
kubectl edit configmap -n dojo-envoy envoy-config
```

Replace the `eds_cluster` block:

**Before (static):**
```yaml
- name: eds_cluster
  type: STATIC
  connect_timeout: 1s
  load_assignment:
    cluster_name: eds_cluster
    endpoints:
      - lb_endpoints:
          - endpoint:
              address:
                socket_address:
                  address: echo-backend
                  port_value: 8080
```

**After (EDS):**
```yaml
- name: eds_cluster
  type: EDS
  connect_timeout: 1s
  eds_cluster_config:
    service_name: eds_cluster
    eds_config:
      resource_api_version: V3
      ads: {}
```

The `service_name: eds_cluster` must match the `cluster_name` in the xDS server's `ClusterLoadAssignment` proto. The xDS server in this setup is pre-configured to serve `eds_cluster`.

### 2. Restart Envoy

```bash
kubectl rollout restart -n dojo-envoy deployment/envoy
kubectl rollout status -n dojo-envoy deployment/envoy --timeout=60s
```

### 3. Verify

```bash
# Check Envoy picked up the EDS endpoints
kubectl exec -n dojo-envoy $(kubectl get pod -n dojo-envoy -l app=envoy -o jsonpath='{.items[0].metadata.name}') \
  -- wget -qO- localhost:9901/clusters | grep eds_cluster
```

Expected output:
```
eds_cluster::observability_name::eds_cluster
eds_cluster::default_priority::max_connections::1024
eds_cluster::10.x.x.x:8080::health_flags::healthy
```

### 4. Run the verifier

```bash
bash courses/course-54-envoy-xds/challenges/01-xds-cluster-discovery/verify.sh
```

## Why It Works

With `type: EDS`, Envoy subscribes to the xDS server's ADS stream and sends a `DiscoveryRequest` for `ClusterLoadAssignment` resources. The xDS server responds with the backend pod's IP and port. When the backend pod restarts and gets a new IP, the xDS server pushes a new `DiscoveryResponse` — Envoy updates its endpoint pool without any restart.
