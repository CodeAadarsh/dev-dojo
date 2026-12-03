# Solution: EDS Dynamic Cluster Discovery

## Root Cause

The `eds_cluster` in the ConfigMap was set to `type: STATIC` with a hardcoded but unreachable endpoint (`127.0.0.1:1`). Static clusters require a pod restart every time backend IPs change. Converting to EDS lets Envoy read endpoint assignments from a file (or gRPC control plane) dynamically.

## Steps

### 1. Edit the ConfigMap

```bash
kubectl edit configmap -n dojo-envoy envoy-config
```

Replace the `eds_cluster` block:

**Before (static, points nowhere):**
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
                  address: 127.0.0.1
                  port_value: 1
```

**After (EDS, reads endpoint file):**
```yaml
- name: eds_cluster
  type: EDS
  connect_timeout: 1s
  eds_cluster_config:
    eds_config:
      path_config_source:
        path: /etc/envoy/eds.yaml
```

The file `/etc/envoy/eds.yaml` is already mounted in the Envoy pod from the `envoy-eds-data` ConfigMap. It contains a `ClusterLoadAssignment` pointing `eds_cluster` at the `echo-backend` Service on port 8080.

### 2. Restart Envoy

```bash
kubectl rollout restart -n dojo-envoy deployment/envoy
kubectl rollout status -n dojo-envoy deployment/envoy --timeout=60s
```

### 3. Verify

```bash
kubectl exec -n dojo-envoy $(kubectl get pod -n dojo-envoy -l app=envoy -o jsonpath='{.items[0].metadata.name}') \
  -- wget -qO- localhost:9901/clusters | grep eds_cluster
```

Expected output:
```
eds_cluster::observability_name::eds_cluster
eds_cluster::default_priority::max_connections::1024
eds_cluster::echo-backend:8080::health_flags::healthy
```

### 4. Run the verifier

```bash
bash courses/course-54-envoy-xds/challenges/01-xds-cluster-discovery/verify.sh
```

## Why It Works

With `type: EDS` and a `path_config_source`, Envoy watches the specified file for a `ClusterLoadAssignment` proto encoded in YAML. When Envoy starts, it reads the file and populates the `eds_cluster` endpoint pool. The file contains `address: echo-backend` which Kubernetes DNS resolves to the backend Service's ClusterIP — resulting in healthy endpoints visible in `/clusters`.

In production, the same EDS API is served over gRPC by a control plane (Istio Pilot, Consul Connect, or a custom go-control-plane server). The file-based approach used here teaches the exact same EDS semantics: Envoy subscribes to `ClusterLoadAssignment` resources identified by `cluster_name`, and updates its endpoint pool when new assignments arrive — no pod restart required.
