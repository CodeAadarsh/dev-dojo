# Solution — L7 HTTP Policy Enforcement

## Explanation

CiliumNetworkPolicy L7 HTTP rules work at Layer 7: the policy selects a port and attaches HTTP method/path conditions. Once any `http` rule exists for a port, that port operates in **default-deny** mode — requests that don't match any HTTP rule are dropped, even if they would have been allowed by L4.

This means: add one `method: GET` rule → all POST, PUT, DELETE, PATCH are automatically denied without needing explicit deny rules.

## Working Policy

```yaml
apiVersion: "cilium.io/v2"
kind: CiliumNetworkPolicy
metadata:
  name: l7-allow-get
  namespace: dojo-cilium
spec:
  endpointSelector:
    matchLabels:
      app: dojo-backend

  ingress:
  - fromEndpoints:
    - matchLabels:
        app: dojo-client
    toPorts:
    - ports:
      - port: "8080"
        protocol: TCP
      rules:
        http:
        - method: GET
          path: "/api"
        - method: GET
          path: "/api/.*"
```

## How It Works

1. `endpointSelector: {app: dojo-backend}` — this policy applies to pods labeled `app=dojo-backend`
2. `fromEndpoints: [{app: dojo-client}]` — only pods labeled `app=dojo-client` are allowed as sources
3. `toPorts: [{port: "8080", protocol: TCP}]` — the rule applies to port 8080
4. `rules.http` — the presence of this field activates L7 proxy enforcement via Cilium's embedded Envoy
5. `method: GET` rules — allow GET to /api and /api/.*. All other requests (POST, PUT, etc.) hit Envoy's default-deny and return HTTP 403

## Verifying the Enforcement

```bash
# Should succeed (200)
kubectl exec -n dojo-cilium dojo-client -- curl -s http://dojo-backend:8080/api

# Should be blocked (403 Access Denied from Envoy)
kubectl exec -n dojo-cilium dojo-client -- curl -s -X POST http://dojo-backend:8080/api

# See the DROPPED flow in Hubble
kubectl -n kube-system port-forward svc/hubble-relay 4245:443 &
hubble observe --namespace dojo-cilium --verdict DROPPED --protocol http
```

## Common Mistakes

**Using `toPorts` without an `http` section**: This creates an L4-only rule that allows all HTTP methods. You must include the `rules.http` block to activate L7 enforcement.

**Forgetting the path field**: An HTTP rule with only `method: GET` matches GET requests to *any* path. Add `path: "/api"` and `path: "/api/.*"` to restrict to specific paths.

**Wrong endpointSelector**: The policy applies *to* the backend (the receiver), not to the client (the sender). The `fromEndpoints` clause specifies allowed senders.
