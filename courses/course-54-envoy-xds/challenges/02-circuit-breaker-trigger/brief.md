# Circuit Breaker: Trigger the Overflow

Your payment service backend is responding slowly under load. Without a circuit breaker, every Envoy worker thread queues an unlimited number of pending requests — adding to the backend's load and making the slowdown worse. The correct response is to configure a `max_pending_requests` threshold: when the pending request queue exceeds this limit, Envoy immediately rejects new requests with 503 and increments `upstream_rq_pending_overflow`.

## Context

`setup.sh` will:
- Deploy an Envoy pod in `dojo-envoy` with a cluster pointing at a **slow backend** (a pod that sleeps 5 seconds before responding)
- The cluster initially has **no** circuit breaker thresholds (defaults: 1024 max pending)
- Deploy the slow backend pod

## Mission

Configure the `slow_backend` cluster with these circuit breaker thresholds:

```yaml
circuit_breakers:
  thresholds:
    - priority: DEFAULT
      max_pending_requests: 1
      max_connections: 10
      max_requests: 10
```

With `max_pending_requests: 1`, any second request arriving while the first is still waiting causes an immediate overflow.

Send 3 rapid concurrent requests to trigger the overflow, then verify that:
- `cluster.slow_backend.upstream_rq_pending_overflow` counter is `> 0` in Envoy stats

`verify.sh` reads `/stats` via kubectl exec and checks the overflow counter.

## Steps

1. Edit the `envoy-config` ConfigMap to add `circuit_breakers` to the `slow_backend` cluster
2. Restart the Envoy deployment
3. Send 3 rapid concurrent requests: `for i in 1 2 3; do kubectl exec -n dojo-envoy curl-pod -- wget -qO- localhost:10000/ & done`
4. Run verify.sh

## Verify

```bash
bash courses/course-54-envoy-xds/challenges/02-circuit-breaker-trigger/verify.sh
```
