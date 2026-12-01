# Challenge 01 — L7 HTTP Policy Enforcement

## Scenario

Cilium is running on your kind cluster with `kubeProxyReplacement=true` and L7 proxy enabled. A backend service is deployed in the `dojo-cilium` namespace that serves both read (GET) and write (POST) operations on port 8080.

Your task: write a `CiliumNetworkPolicy` that restricts access so that:
- `GET /api` and `GET /api/.*` paths are **allowed** from the client pod
- `POST /api` and any POST to any path are **denied**
- All other methods (PUT, DELETE, etc.) are **denied**

The policy must select the `backend` pods by label `app=dojo-backend` and allow ingress only from pods labeled `app=dojo-client`.

## What You'll Learn

- CiliumNetworkPolicy L7 HTTP rule syntax
- How Cilium redirects matching flows through its embedded Envoy proxy
- The default-deny semantics of L7 rules: once an http section exists, all requests not matching a rule are dropped
- How to verify L7 policy state via kubectl jsonpath without jq

## Setup

```bash
bash setup.sh
```

Setup deploys:
- `dojo-backend` Deployment (nginx serving /api with GET/POST responses)
- `dojo-client` Pod (curl-based client)
- Both in the `dojo-cilium` namespace
- **No network policy installed** — you install it

## Task

1. Write a `CiliumNetworkPolicy` named `l7-allow-get` in the `dojo-cilium` namespace
2. Apply it: `kubectl apply -f your-policy.yaml`
3. Verify GET works from the client: `kubectl exec -n dojo-cilium dojo-client -- curl -s http://dojo-backend:8080/api`
4. Verify POST is denied: `kubectl exec -n dojo-cilium dojo-client -- curl -s -X POST http://dojo-backend:8080/api`
5. Run `verify.sh` to confirm the policy structure and get the flag

## Verification

```bash
bash verify.sh
```

The verifier checks:
- A `CiliumNetworkPolicy` named `l7-allow-get` exists in `dojo-cilium`
- The `endpointSelector` selects `app=dojo-backend`
- The `ingress[0].fromEndpoints[0].matchLabels` includes `app=dojo-client`
- The `toPorts[0].rules.http` array contains a rule with `method: GET`
- The `toPorts[0].ports[0].port` is `"8080"`
