# Solution: Outlier Detection Ejection

## Edit the ConfigMap

```bash
kubectl edit configmap -n dojo-envoy envoy-od-config
```

Add `outlier_detection` to the `mixed_backends` cluster:

```yaml
clusters:
  - name: mixed_backends
    connect_timeout: 1s
    type: STATIC
    lb_policy: ROUND_ROBIN
    outlier_detection:
      consecutive_5xx: 3
      base_ejection_time: 30s
      max_ejection_percent: 50
      enforcing_consecutive_5xx: 100
    load_assignment:
      cluster_name: mixed_backends
      endpoints:
        - lb_endpoints:
            - endpoint:
                address:
                  socket_address:
                    address: good-backend
                    port_value: 8080
            - endpoint:
                address:
                  socket_address:
                    address: bad-backend
                    port_value: 8080
```

## Restart Envoy

```bash
kubectl rollout restart -n dojo-envoy deployment/envoy-od
kubectl rollout status -n dojo-envoy deployment/envoy-od --timeout=60s
```

## Trigger the Ejection

```bash
ENVOY_POD=$(kubectl get pod -n dojo-envoy -l app=envoy-od -o jsonpath='{.items[0].metadata.name}')
# Send 10 requests — round-robin hits bad-backend on requests 2, 4, 6 → 3 consecutive 5xx → ejection
for i in $(seq 1 10); do
  kubectl exec -n dojo-envoy "$ENVOY_POD" -- wget -qO- localhost:10000/ 2>/dev/null; echo
done
```

## Verify Ejection

```bash
# Check ejection stats
kubectl exec -n dojo-envoy "$ENVOY_POD" -- wget -qO- localhost:9901/stats | grep ejection
# Expected: cluster.mixed_backends.outlier_detection.ejections_active: 1

# Check /clusters for endpoint health
kubectl exec -n dojo-envoy "$ENVOY_POD" -- wget -qO- localhost:9901/clusters | grep mixed_backends
```

## Run the Verifier

```bash
bash courses/course-54-envoy-xds/challenges/06-outlier-detection-ejection/verify.sh
```

## Why It Works

With `consecutive_5xx: 3`, Envoy tracks the last N responses per endpoint. When bad-backend returns its 3rd consecutive 500, Envoy sets its health status to ejected and removes it from the load balancer pool. The `ejections_active` gauge increments. After `base_ejection_time: 30s`, bad-backend is re-inserted — if it still returns 500, it's ejected again for 60s (exponential back-off).
