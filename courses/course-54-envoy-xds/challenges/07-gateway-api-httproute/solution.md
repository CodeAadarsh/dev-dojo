# Solution: Gateway API HTTPRoute

## Create the Resources

```bash
kubectl apply -f - <<'EOF'
apiVersion: gateway.networking.k8s.io/v1
kind: GatewayClass
metadata:
  name: envoy-gateway
spec:
  controllerName: gateway.envoyproxy.io/gatewayclass-controller
---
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
          from: Same
---
apiVersion: gateway.networking.k8s.io/v1
kind: HTTPRoute
metadata:
  name: dojo-routes
  namespace: dojo-envoy
spec:
  parentRefs:
    - name: dojo-gateway
      namespace: dojo-envoy
      sectionName: http
  rules:
    - matches:
        - path:
            type: PathPrefix
            value: /api
      backendRefs:
        - name: api-service
          port: 8080
    - matches:
        - path:
            type: PathPrefix
            value: /web
      backendRefs:
        - name: web-service
          port: 8080
EOF
```

## Check Status

```bash
# Check Gateway status
kubectl get gateway -n dojo-envoy dojo-gateway -o jsonpath='{.status.conditions}' | python3 -m json.tool

# Check HTTPRoute status
kubectl get httproute -n dojo-envoy dojo-routes -o yaml
# Look for: .status.parents[0].conditions[type=Accepted].status = "True"
```

## Run the Verifier

```bash
bash courses/course-54-envoy-xds/challenges/07-gateway-api-httproute/verify.sh
```

## Why It Works

The GatewayClass names the controller (`gateway.envoyproxy.io/gatewayclass-controller`). The Envoy Gateway controller watches for GatewayClass resources matching this name and processes any Gateway that references it. The Gateway declares a listener on port 80 with `allowedRoutes.namespaces.from: Same` — only HTTPRoutes in the same namespace (`dojo-envoy`) can attach. The HTTPRoute attaches to the Gateway via `parentRefs.sectionName: http`, which must match the listener name. The controller translates these resources to xDS config and pushes to the managed Envoy instance. The HTTPRoute status conditions are written by the controller to signal successful acceptance and resolution.
