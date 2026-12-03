# Cilium Service Mesh: Sidecar-Free mTLS, Envoy Integration, and Gateway API

> **Module 08 · Course 55** — Traditional service meshes (Istio, Linkerd) inject sidecar proxy containers into every pod. Cilium's service mesh is sidecar-free: mTLS, L7 load balancing, and traffic management are handled by per-node Envoy instances managed by Cilium, combined with eBPF socket-level interception. This module covers the architecture, mTLS configuration, Envoy integration, and Kubernetes Gateway API support.

---

## Why Sidecar-Free Service Mesh

Sidecar service meshes inject an Envoy (or Linkerd-proxy) container into every pod. This model has real costs:

- **Resource overhead**: 10–50 MB RSS + 1–5% CPU per sidecar, multiplied by pod count
- **Startup latency**: pods cannot receive traffic until the sidecar is ready
- **Operational complexity**: sidecar injection via webhooks can break in edge cases; sidecar version upgrades require pod restarts
- **Language/runtime coupling**: sidecar injection requires mutating webhook cooperation with the deployment pipeline

Cilium's service mesh avoids all sidecars. The key insight: Cilium already has a per-node Envoy instance for L7 policy enforcement. The service mesh reuses that same Envoy, configured via `CiliumEnvoyConfig` CRD.

```
Sidecar model:
  pod-A [app + sidecar-proxy] ──► pod-B [app + sidecar-proxy]
                                            ^
                                   mTLS handled here (sidecar)

Cilium model:
  pod-A [app] ──► node-A Envoy ──► node-B Envoy ──► pod-B [app]
                       ^                   ^
              mTLS on the inter-node connection (not in-pod)
```

The tradeoff: sidecar-free means per-node granularity, not per-pod granularity for some advanced mesh features (request-level retries are per-node, not per-pod).

---

## Enabling Cilium Service Mesh

```bash
helm upgrade cilium cilium/cilium \
  --namespace kube-system \
  --version v1.15.5 \
  --reuse-values \
  --set kubeProxyReplacement=true \
  --set socketLB.enabled=true \
  --set envoy.enabled=true \
  --set l7Proxy=true \
  --set ingressController.enabled=true \
  --set ingressController.loadbalancerMode=dedicated
```

After enabling:

```bash
kubectl -n kube-system get pods -l app.kubernetes.io/name=cilium-envoy
# cilium-envoy-xxxx   Running   # DaemonSet: one Envoy per node
```

---

## mTLS with Cilium

Cilium implements mTLS using SPIFFE identities. Each pod gets a certificate derived from its Cilium identity (the same numeric identity used by BPF policy).

**Enable mTLS:**

```yaml
# Helm values
authentication:
  mutual:
    spire:
      enabled: true
      install:
        enabled: true    # deploy SPIRE server as part of Cilium
```

Or use an external SPIRE server:

```yaml
authentication:
  mutual:
    spire:
      enabled: true
      install:
        enabled: false
      adminSocketPath: /run/spire/sockets/admin.sock
      agentSocketPath: /run/spire/sockets/agent.sock
```

**CiliumNetworkPolicy with mTLS authentication:**

```yaml
apiVersion: "cilium.io/v2"
kind: CiliumNetworkPolicy
metadata:
  name: require-mtls
  namespace: payments
spec:
  endpointSelector:
    matchLabels:
      app: payments-api
  ingress:
  - fromEndpoints:
    - matchLabels:
        app: checkout
    authentication:
      mode: required       # deny if mTLS handshake fails
    toPorts:
    - ports:
      - port: "8080"
        protocol: TCP
```

With `authentication.mode: required`, Cilium drops the connection if the client does not present a valid SPIFFE certificate from the same trust domain. The certificate validation happens in Envoy; the BPF program defers the final verdict until Envoy confirms the handshake.

**Check mTLS state:**

```bash
kubectl -n kube-system exec ds/cilium -- cilium monitor --type=auth
# Shows successful and failed mTLS authentications
```

---

## CiliumEnvoyConfig: Direct Envoy Configuration

The `CiliumEnvoyConfig` (CEC) CRD allows injecting Envoy xDS resources directly — listeners, clusters, routes, and filters — without sidecars:

```yaml
apiVersion: cilium.io/v2
kind: CiliumEnvoyConfig
metadata:
  name: http-load-balancer
  namespace: payments
spec:
  services:
  - name: payments-api
    namespace: payments
  resources:
  - "@type": type.googleapis.com/envoy.config.listener.v3.Listener
    name: payments-listener
    filter_chains:
    - filters:
      - name: envoy.filters.network.http_connection_manager
        typed_config:
          "@type": type.googleapis.com/envoy.extensions.filters.network.http_connection_manager.v3.HttpConnectionManager
          stat_prefix: payments
          route_config:
            name: local_route
            virtual_hosts:
            - name: payments
              domains: ["*"]
              routes:
              - match:
                  prefix: "/api/v1/"
                route:
                  weighted_clusters:
                    clusters:
                    - name: payments-v1
                      weight: 90
                    - name: payments-v2
                      weight: 10
```

This configures canary traffic splitting at 90/10 — no Istio VirtualService, no sidecar. The Envoy configuration is applied to the per-node Envoy instances handling traffic to the `payments-api` Service.

---

## Kubernetes Ingress with Cilium

Cilium provides an Ingress controller backed by Envoy. No separate nginx-ingress or Traefik needed:

```yaml
apiVersion: networking.k8s.io/v1
kind: Ingress
metadata:
  name: app-ingress
  namespace: payments
  annotations:
    ingress.cilium.io/loadbalancer-mode: "dedicated"   # or "shared"
spec:
  ingressClassName: cilium
  rules:
  - host: payments.example.com
    http:
      paths:
      - path: /api
        pathType: Prefix
        backend:
          service:
            name: payments-api
            port:
              number: 8080
  tls:
  - hosts:
    - payments.example.com
    secretName: payments-tls-secret
```

Cilium creates an Envoy listener for the Ingress. With `loadbalancer-mode: dedicated`, each Ingress gets its own LoadBalancer IP (provisioned via LB-IPAM). With `shared`, all Ingresses share one LB IP, differentiated by Host header.

---

## Kubernetes Gateway API

Cilium ≥ 1.14 implements the [Kubernetes Gateway API](https://gateway-api.sigs.k8s.io/) — the successor to Ingress, with richer semantics:

```yaml
# GatewayClass (cluster-scoped)
apiVersion: gateway.networking.k8s.io/v1
kind: GatewayClass
metadata:
  name: cilium
spec:
  controllerName: io.cilium/gateway-controller

# Gateway (owns the IP/port)
apiVersion: gateway.networking.k8s.io/v1
kind: Gateway
metadata:
  name: prod-gateway
  namespace: infra
spec:
  gatewayClassName: cilium
  listeners:
  - name: http
    port: 80
    protocol: HTTP
    allowedRoutes:
      namespaces:
        from: All

# HTTPRoute (application team owns this)
apiVersion: gateway.networking.k8s.io/v1
kind: HTTPRoute
metadata:
  name: payments-route
  namespace: payments
spec:
  parentRefs:
  - name: prod-gateway
    namespace: infra
  hostnames:
  - "payments.example.com"
  rules:
  - matches:
    - path:
        type: PathPrefix
        value: /api
    backendRefs:
    - name: payments-api
      port: 8080
      weight: 100
```

**Traffic mirroring** via Gateway API:

```yaml
rules:
- matches:
  - path:
      type: PathPrefix
      value: /api
  backendRefs:
  - name: payments-api
    port: 8080
  filters:
  - type: RequestMirror
    requestMirror:
      backendRef:
        name: payments-api-canary
        port: 8080
```

This mirrors 100% of traffic to the canary without affecting the primary. The canary receives requests but its responses are discarded.

---

## Layer 7 Load Balancing

With Cilium service mesh, L7 load balancing in Envoy replaces L4 load balancing in BPF for Services that need it:

```yaml
# Mark a service to use L7 load balancing
apiVersion: v1
kind: Service
metadata:
  name: grpc-service
  namespace: payments
  annotations:
    service.cilium.io/envoy-lb: "true"      # route via Envoy
    service.cilium.io/lb-algorithm: "round_robin"  # or least_request, random
spec:
  ports:
  - port: 9090
    protocol: TCP
    appProtocol: kubernetes.io/h2c           # HTTP/2 cleartext (gRPC)
```

L7 LB enables:
- gRPC stream-level load balancing (not connection-level)
- Retries and circuit breaking via CiliumEnvoyConfig
- Detailed per-route metrics in Envoy's admin interface

---

## Observability in Service Mesh Mode

With the service mesh enabled, Hubble gains additional L7 visibility from Envoy:

```bash
# See all HTTP requests including retried requests
hubble observe --protocol http --namespace payments

# See per-service error rates
hubble observe --verdict DROPPED --namespace payments

# Envoy access logs (via Cilium's Envoy config)
kubectl -n kube-system exec ds/cilium -- \
  cilium monitor --type l7 --related-to <endpoint-id>
```

Envoy metrics from the per-node instances are available at:

```bash
kubectl -n kube-system port-forward ds/cilium-envoy 9901:9901 &
curl localhost:9901/stats/prometheus | grep envoy_cluster_upstream_rq_total
```

---

## Key Takeaways

- Cilium service mesh eliminates sidecars by running a per-node Envoy instance and using eBPF socket interception to route traffic through it.
- mTLS uses SPIFFE identities derived from Cilium's existing endpoint identity model — no separate certificate management system needed.
- `CiliumEnvoyConfig` allows direct xDS configuration of the per-node Envoy, enabling canary deployments, retries, and circuit breaking without Istio.
- The Kubernetes Gateway API is the recommended ingress mechanism in Cilium ≥ 1.14, replacing both Kubernetes Ingress and Cilium-specific annotations.
- L7 load balancing for gRPC and HTTP/2 requires routing through Envoy; annotate the Service with `service.cilium.io/envoy-lb=true`.

## Debugging Cilium Service Mesh

| Symptom | Likely cause | Fix |
|---------|-------------|-----|
| mTLS connections fail with "certificate verify failed" | SPIRE server not running or SPIFFE trust domain mismatch between clusters | Check `kubectl -n kube-system get pods -l app=spire-server`; verify trust domain in SPIRE config |
| `cilium monitor --type=auth` shows auth failures for expected connections | The `authentication.mode: required` policy is enforced but one side doesn't have SPIRE running | Enable SPIRE on both source and destination nodes before applying the mTLS policy |
| CiliumEnvoyConfig changes have no effect | The Envoy xDS update hasn't been pushed; the CEC namespace/service selector doesn't match | Check `kubectl -n kube-system logs ds/cilium | grep envoy`; verify `spec.services` matches the service name and namespace exactly |
| Ingress with `ingressClassName: cilium` has no external IP | Cilium Ingress controller not enabled or `ingressController.enabled=false` in Helm | Upgrade Cilium with `--set ingressController.enabled=true` |
| Gateway API HTTPRoute is not routing traffic | GatewayClass `io.cilium/gateway-controller` not created or gateway controller not running | Apply the GatewayClass resource; verify `cilium status` shows Gateway API support enabled |
| Canary traffic split shows 100% going to one backend | Envoy weighted cluster weights sum is wrong or CiliumEnvoyConfig has a syntax error | Verify `weight` values in the `weighted_clusters` list sum to 100; check Envoy admin for route config |
| L7 LB for gRPC traffic load-balances at connection level, not stream level | Service is not annotated `service.cilium.io/envoy-lb: "true"` or `appProtocol` is not set | Add the annotation and set `appProtocol: kubernetes.io/h2c` on the port spec |

### Diagnose each

```bash
# Check per-node Envoy instances are running
kubectl -n kube-system get pods -l app.kubernetes.io/name=cilium-envoy

# Check mTLS authentication events
kubectl -n kube-system exec ds/cilium -- cilium monitor --type=auth

# View Envoy admin stats for a specific cluster
kubectl -n kube-system port-forward ds/cilium-envoy 9901:9901 &
curl -s localhost:9901/stats/prometheus | grep envoy_cluster_upstream_rq

# Check if Gateway API is enabled
kubectl get gatewayclass cilium -o jsonpath='{.status.conditions}'

# Check CiliumEnvoyConfig status and applied resources
kubectl get ciliumenvoyconfig -A
kubectl -n kube-system logs ds/cilium | grep -i "envoy\|xds" | tail -20
```

## Checkpoint

You're ready for the next module when you can, without looking anything up:

1. Explain the sidecar model vs the Cilium service mesh model and name three resource overhead costs that sidecars add.
2. Describe how Cilium uses per-node Envoy instances rather than sidecar Envoy instances and explain the per-node vs per-pod granularity tradeoff.
3. Explain what SPIFFE identities are, how Cilium derives them from endpoint identities, and why no separate certificate management system is needed.
4. Write the `CiliumNetworkPolicy` snippet that requires mTLS authentication on port 8080 for connections from `app=checkout`.
5. Explain what `CiliumEnvoyConfig` allows you to configure and describe how to implement a 90/10 canary traffic split using it.
6. Explain the difference between `Ingress` with `ingressClassName: cilium` and a Gateway API `Gateway` + `HTTPRoute`, and name two features that Gateway API adds.
7. Describe what `service.cilium.io/envoy-lb: "true"` enables for gRPC services and explain why L4 BPF load balancing is insufficient for gRPC streams.
8. Explain what traffic mirroring via Gateway API `RequestMirror` does and describe how to use it to test a canary without affecting production traffic.
9. Describe how Hubble observability changes with the service mesh enabled and name the additional Envoy metrics you can scrape from the per-node Envoy admin port.

➡ Next: Challenge 01 — L7 Policy Enforcement
