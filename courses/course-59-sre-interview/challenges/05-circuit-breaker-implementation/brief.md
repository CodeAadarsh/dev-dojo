# Challenge 05 — Circuit Breaker Implementation

## Objective

A flaky downstream service is deployed in the `dojo-sre-cb` namespace. When it fails, it hangs for 30 seconds before returning a 503, consuming connection pool resources and causing cascading failures upstream.

Your task: implement a circuit breaker using an Envoy-based `DestinationRule` (Istio-style) on the `flaky-service` Service in the `dojo-sre-cb` namespace.

## Setup

Run `setup.sh` to deploy:
- A flaky service (`nginx:1.27-alpine`) that returns errors 60% of the time
- A consumer service that calls the flaky service
- The Istio CRD for DestinationRule (minimal installation)

## Circuit Breaker Requirements

Create a `DestinationRule` named `flaky-service-cb` in namespace `dojo-sre-cb` with:

**Connection pool limits:**
- TCP max connections: 100
- HTTP max requests per connection: 1
- HTTP pending requests: 50

**Outlier detection (circuit breaker):**
- Consecutive 5xx errors to open circuit: **5**
- Interval for analysis: 10s
- Base ejection time: 30s
- Max ejection percent: **100**

## Verification

`verify.sh` checks:
1. DestinationRule `flaky-service-cb` exists in namespace `dojo-sre-cb`
2. `consecutiveGatewayErrors: 5` or `consecutive5xxErrors: 5` is present
3. `maxEjectionPercent: 100` is present

## Hints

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
