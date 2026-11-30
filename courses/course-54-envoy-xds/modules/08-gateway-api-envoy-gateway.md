# Gateway API & Envoy Gateway

Kubernetes Ingress has been the standard for HTTP routing since 2015, but it was designed for a simple use case: expose a Service on a path. Modern requirements — traffic weighting, header-based routing, cross-namespace backends, protocol-specific routing (gRPC, TLS passthrough) — required vendor-specific annotations that differ across every implementation. The Kubernetes Gateway API is the successor: a first-class API with explicit role separation, rich routing semantics, and extensibility designed from the start.

---

## 1. The Kubernetes Ingress Problem

The classic Ingress API has a fixed schema that covers only path-based HTTP routing:

```yaml
apiVersion: networking.k8s.io/v1
kind: Ingress
spec:
  rules:
    - host: api.example.com
      http:
        paths:
          - path: /v1
            pathType: Prefix
            backend:
              service:
                name: api-v1
                port:
                  number: 80
```

For anything beyond this — canary weights, header routing, rate limits, authentication — you annotate the Ingress with controller-specific annotations. The same function (rate limit) looks different in every implementation: `nginx.ingress.kubernetes.io/limit-rps` vs `konghq.com/plugins` vs `traefik.ingress.kubernetes.io/router.middlewares`. None of them are portable.

---

## 2. Gateway API Design

The Gateway API introduces four core resource types organized by role:

| Resource | API Group | Managed by | Purpose |
|---------|-----------|-----------|---------|
| `GatewayClass` | `gateway.networking.k8s.io` | Infrastructure admin | Defines the controller implementation (Envoy Gateway, Istio, etc.) |
| `Gateway` | `gateway.networking.k8s.io` | Cluster operator | Declares a listener (port, protocol, TLS) and its attachment policy |
| `HTTPRoute` | `gateway.networking.k8s.io` | Application developer | Defines HTTP routing rules for a Gateway |
| `ReferenceGrant` | `gateway.networking.k8s.io` | Namespace owner | Allows cross-namespace references (Route → Service in another namespace) |

This role separation is intentional: a cluster operator controls which ports the gateway listens on; an application developer controls which routes their Service receives.

---

## 3. GatewayClass

A `GatewayClass` names the controller that implements it:

```yaml
apiVersion: gateway.networking.k8s.io/v1
kind: GatewayClass
metadata:
  name: envoy-gateway
spec:
  controllerName: gateway.envoyproxy.io/gatewayclass-controller
```

The `controllerName` matches what the Envoy Gateway controller watches. Multiple controllers can coexist in one cluster with different `GatewayClass` names.

---

## 4. Gateway

A `Gateway` instance declares a listener:

```yaml
apiVersion: gateway.networking.k8s.io/v1
kind: Gateway
metadata:
  name: dojo-gateway
  namespace: dojo-envoy
spec:
  gatewayClassName: envoy-gateway
  listeners:
    - name: http
      port: 80
      protocol: HTTP
      allowedRoutes:
        namespaces:
          from: Same  # only HTTPRoutes in the same namespace can attach
    - name: https
      port: 443
      protocol: HTTPS
      tls:
        mode: Terminate
        certificateRefs:
          - name: api-tls-cert
            kind: Secret
      allowedRoutes:
        namespaces:
          from: All   # HTTPRoutes from any namespace can attach
```

The `allowedRoutes.namespaces.from` field is the key security boundary: `Same` restricts attachment to the Gateway's namespace; `All` allows cross-namespace attachment; `Selector` uses label selectors.

---

## 5. HTTPRoute

An `HTTPRoute` attaches to a Gateway and defines routing rules:

```yaml
apiVersion: gateway.networking.k8s.io/v1
kind: HTTPRoute
metadata:
  name: api-route
  namespace: dojo-envoy
spec:
  parentRefs:
    - name: dojo-gateway
      namespace: dojo-envoy
      sectionName: http   # attach to the "http" listener only
  hostnames:
    - "api.example.com"
  rules:
    - matches:
        - path:
            type: PathPrefix
            value: /api
          headers:
            - name: x-version
              value: "v2"
      backendRefs:
        - name: api-v2
          port: 8080
          weight: 100
    - matches:
        - path:
            type: PathPrefix
            value: /api
      backendRefs:
        - name: api-v1
          port: 8080
          weight: 90
        - name: api-v2
          port: 8080
          weight: 10
    - matches:
        - path:
            type: PathPrefix
            value: /web
      backendRefs:
        - name: web-frontend
          port: 3000
    - matches:
        - path:
            type: Exact
            value: /health
      backendRefs:
        - name: healthcheck-backend
          port: 8080
```

This HTTPRoute handles:
1. `x-version: v2` header + `/api` prefix → all to api-v2
2. `/api` prefix (no version header) → 90/10 split between api-v1 and api-v2
3. `/web` prefix → web-frontend
4. `/health` exact → healthcheck-backend

---

## 6. HTTPRoute Status Conditions

The controller reconciles each HTTPRoute and writes status conditions on it. This is the standard way to verify that an HTTPRoute is accepted and programmed:

```yaml
status:
  parents:
    - controllerName: gateway.envoyproxy.io/gatewayclass-controller
      parentRef:
        group: gateway.networking.k8s.io
        kind: Gateway
        name: dojo-gateway
        namespace: dojo-envoy
        sectionName: http
      conditions:
        - type: Accepted
          status: "True"
          reason: Accepted
          message: Route is accepted
        - type: ResolvedRefs
          status: "True"
          reason: ResolvedRefs
          message: Resolved all the Object references for the Route
```

`Accepted: True` means the Gateway controller accepted the route. `ResolvedRefs: True` means all backend Service references resolved (the Services exist and the ReferenceGrant is in place if cross-namespace). Both must be True for traffic to flow.

If a backend Service does not exist: `ResolvedRefs: False` with `reason: BackendNotFound`. If the namespace is not allowed: `Accepted: False` with `reason: NotAllowedByListeners`.

---

## 7. Envoy Gateway Architecture

Envoy Gateway is a Kubernetes-native implementation of the Gateway API backed by Envoy Proxy. It manages:
- Creating and managing Envoy deployments (one per Gateway or shared)
- Translating Gateway API resources into Envoy xDS config (listeners, routes, clusters)
- Pushing xDS updates to managed Envoy instances via ADS

```
Kubernetes API server
    │  watches: GatewayClass, Gateway, HTTPRoute, ReferenceGrant
    │  watches: BackendTLSPolicy, SecurityPolicy, EnvoyProxy (EG-specific CRDs)
    ▼
Envoy Gateway controller (gateway-system namespace)
    │
    │  translates → xDS
    ▼
go-control-plane snapshot cache
    │
    │  ADS stream
    ▼
Managed Envoy Deployment (dojo-envoy namespace)
```

The `EnvoyProxy` CRD is Envoy Gateway's extension point for Envoy-specific configuration that the standard Gateway API does not cover:

```yaml
apiVersion: gateway.envoyproxy.io/v1alpha1
kind: EnvoyProxy
metadata:
  name: custom-proxy-config
  namespace: dojo-envoy
spec:
  provider:
    type: Kubernetes
    kubernetes:
      envoyDeployment:
        replicas: 2
        container:
          image: docker.io/envoyproxy/envoy:v1.30.1
          resources:
            limits:
              cpu: "2"
              memory: "1Gi"
  logging:
    level:
      default: info
```

Reference the `EnvoyProxy` from a `Gateway`:
```yaml
spec:
  gatewayClassName: envoy-gateway
  infrastructure:
    parametersRef:
      group: gateway.envoyproxy.io
      kind: EnvoyProxy
      name: custom-proxy-config
```

---

## 8. Advanced HTTPRoute Features

**Request mirroring** (send a copy to a shadow service):
```yaml
filters:
  - type: RequestMirror
    requestMirror:
      backendRef:
        name: shadow-backend
        port: 8080
      percent:
        value: 10
```

**URL rewriting**:
```yaml
filters:
  - type: URLRewrite
    urlRewrite:
      path:
        type: ReplaceFullPath
        replaceFullPath: /v2/health
```

**Request header modification**:
```yaml
filters:
  - type: RequestHeaderModifier
    requestHeaderModifier:
      add:
        - name: x-gateway-name
          value: dojo-gateway
      remove:
        - x-internal-only
```

---

## Debugging

| Problem | Where to check |
|---------|---------------|
| HTTPRoute not accepting traffic | `kubectl get httproute -n dojo-envoy -o yaml` → `.status.parents[].conditions` |
| Backend 503 | `kubectl get httproute` → `ResolvedRefs: False` → Service missing or wrong port |
| Cross-namespace backend not resolving | Check `ReferenceGrant` exists in the backend's namespace granting access |
| Traffic not reaching new route | Gateway controller logs: `kubectl logs -n gateway-system deploy/envoy-gateway` |

---

## Checkpoint

**1. What problem does the Gateway API solve that Kubernetes Ingress does not?**

Ingress has a minimal fixed schema; advanced features require vendor-specific annotations that are not portable across implementations. Gateway API provides a rich, standardized schema for path/header/weight routing, role separation (GatewayClass owned by infra, Gateway by ops, HTTPRoute by developers), cross-namespace references, and extensible policies — all without vendor annotations.

**2. What is the role separation between GatewayClass, Gateway, and HTTPRoute? Who manages each?**

GatewayClass: defined by the infrastructure admin, names the controller implementation. Gateway: managed by the cluster operator, declares listeners (port, protocol, TLS) and namespace attachment policy. HTTPRoute: managed by the application developer, defines routing rules and backend references. This separation means app developers cannot change which port the gateway listens on, and infra admins cannot accidentally break app routing rules.

**3. An HTTPRoute has `Accepted: True` but `ResolvedRefs: False`. What does this mean operationally?**

The Gateway accepted the route (it matches a listener, the namespace is allowed), but one or more backend Service references could not be resolved — the Service doesn't exist, the port doesn't match, or a ReferenceGrant is missing for a cross-namespace reference. Traffic cannot flow to the unresolved backend. Check `kubectl get service` for the referenced backend and `kubectl get referencegrant` if it's cross-namespace.

**4. What is the EnvoyProxy CRD? What does it configure that HTTPRoute cannot?**

EnvoyProxy is an Envoy Gateway extension CRD that configures Envoy-specific deployment and runtime settings: number of replicas, container image version, resource limits, Envoy log levels, and proxy-level features that the standard Gateway API does not expose. Reference it from a Gateway via `infrastructure.parametersRef`.

**5. How does Envoy Gateway translate Gateway API resources into Envoy config? What does it use for the control plane?**

Envoy Gateway watches Gateway API resources via Kubernetes informers, translates them into xDS resources (Listeners from Gateway listeners, Routes from HTTPRoute rules, Clusters from Service backends, Endpoints from EndpointSlices), and stores them in a go-control-plane SnapshotCache. The managed Envoy instances connect to the Envoy Gateway controller via an ADS stream and receive the translated config as standard xDS updates.

➡ This completes the module series. Apply what you have learned through the eight challenges.
