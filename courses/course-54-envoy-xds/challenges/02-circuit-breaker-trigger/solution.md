# Solution: Circuit Breaker Trigger

## Edit the ConfigMap

```bash
kubectl edit configmap -n dojo-envoy envoy-cb-config
```

Add `circuit_breakers` to the `slow_backend` cluster:

```yaml
clusters:
  - name: slow_backend
    connect_timeout: 2s
    type: STRICT_DNS
    lb_policy: ROUND_ROBIN
    circuit_breakers:
      thresholds:
        - priority: DEFAULT
          max_pending_requests: 1
          max_connections: 10
          max_requests: 10
    load_assignment:
      cluster_name: slow_backend
      endpoints:
        - lb_endpoints:
            - endpoint:
                address:
                  socket_address:
                    address: slow-backend
                    port_value: 8080
```

## Restart Envoy

```bash
kubectl rollout restart -n dojo-envoy deployment/envoy-cb
kubectl rollout status -n dojo-envoy deployment/envoy-cb --timeout=60s
```

## Trigger the Overflow

The slow backend sleeps 5 seconds. With `max_pending_requests: 1`, any second request during that 5-second window overflows.

```bash
ENVOY_POD=$(kubectl get pod -n dojo-envoy -l app=envoy-cb -o jsonpath='{.items[0].metadata.name}')
# Send 3 concurrent requests — requests 2 and 3 will overflow
kubectl exec -n dojo-envoy "$ENVOY_POD" -- sh -c \
  'wget -qO- localhost:10000/ & wget -qO- localhost:10000/ & wget -qO- localhost:10000/ & wait'
```

## Verify the Counter

```bash
kubectl exec -n dojo-envoy "$ENVOY_POD" -- wget -qO- localhost:9901/stats | \
  grep upstream_rq_pending_overflow
# Expected: cluster.slow_backend.upstream_rq_pending_overflow: 2
```

## Run the Verifier

```bash
bash courses/course-54-envoy-xds/challenges/02-circuit-breaker-trigger/verify.sh
```

## Why It Works

`max_pending_requests: 1` means Envoy's connection pool will queue at most 1 request waiting for an available connection. When request 1 is in-flight (stuck in the 5-second sleep), request 2 enters the pending queue (now full at 1). Request 3 arrives, the queue is full, Envoy immediately returns 503 and increments `upstream_rq_pending_overflow`. The overflow counter is a signal that the backend is overwhelmed — not that Envoy is broken.
