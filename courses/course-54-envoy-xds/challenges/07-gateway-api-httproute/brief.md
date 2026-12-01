# Gateway API: HTTPRoute with Two Backends

The Gateway API replaces Ingress with a role-separated, feature-rich model. Your task is to build the complete Gateway API chain: GatewayClass → Gateway → HTTPRoute, routing `/api` and `/web` to separate backends.

## Context

Envoy Gateway CRDs are installed. Two Services are deployed: `api-service:8080` and `web-service:8080`.

## Mission

Create these three resources in namespace `dojo-envoy`:

**GatewayClass** (cluster-scoped):
- `controllerName: gateway.envoyproxy.io/gatewayclass-controller`

**Gateway** (namespace: `dojo-envoy`):
- Listener: name=`http`, port=80, protocol=HTTP
- `allowedRoutes.namespaces.from: Same`

**HTTPRoute** (namespace: `dojo-envoy`):
- `parentRefs` pointing to your Gateway
- Rule 1: `PathPrefix /api` → `api-service:8080`
- Rule 2: `PathPrefix /web` → `web-service:8080`

## Verify

```bash
bash courses/course-54-envoy-xds/challenges/07-gateway-api-httproute/verify.sh
```

The verifier checks that the HTTPRoute has `Accepted=True` in its status conditions.
