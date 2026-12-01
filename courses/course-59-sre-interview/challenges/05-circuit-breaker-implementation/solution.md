# Solution — Circuit Breaker Implementation

## The DestinationRule

```yaml
apiVersion: networking.istio.io/v1alpha3
kind: DestinationRule
metadata:
  name: flaky-service-cb
  namespace: dojo-sre-cb
spec:
  host: flaky-service
  trafficPolicy:
    connectionPool:
      tcp:
        maxConnections: 100
      http:
        http1MaxPendingRequests: 50
        maxRequestsPerConnection: 1
    outlierDetection:
      consecutiveGatewayErrors: 5
      interval: 10s
      baseEjectionTime: 30s
      maxEjectionPercent: 100
```

## Apply

```bash
kubectl apply -f solution-dr.yaml
bash verify.sh
```

## What This Does

**connectionPool.tcp.maxConnections: 100**
Limits the maximum concurrent TCP connections to the flaky service. Prevents connection pool exhaustion from cascading to all upstream services.

**connectionPool.http.maxRequestsPerConnection: 1**
Forces connection recycling after each request. Prevents long-lived connections from accumulating on a degraded host.

**outlierDetection.consecutiveGatewayErrors: 5**
After 5 consecutive 5xx responses from a pod, Envoy ejects that pod from the load balancing pool (circuit opens for that endpoint).

**outlierDetection.maxEjectionPercent: 100**
All pods can be ejected if all are unhealthy. This is aggressive but correct — returning errors to the caller is better than hanging on a cluster of broken pods.

**outlierDetection.baseEjectionTime: 30s**
The ejected pod gets a 30-second cooling period before Envoy tries it again (half-open state).

## Interview Answer

"I implement circuit breaking at the mesh layer using Envoy outlier detection. After 5 consecutive gateway errors, the failing pod is ejected from load balancing for 30 seconds. This prevents the caller from accumulating timeouts waiting for a broken endpoint. Setting maxEjectionPercent to 100 means we prefer a fast-fail to a slow-fail even if the entire backend is degraded — it forces the upstream service to handle the error explicitly rather than hanging."
