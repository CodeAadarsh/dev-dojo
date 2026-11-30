# Challenge 04 — Identity-Based Service Isolation

## Scenario

You have three services in `dojo-cilium` with the following intended access pattern:

```
frontend (app=iso-frontend)
    │
    │  port 8081
    ▼
api (app=iso-api)
    │
    │  port 8082
    ▼
db (app=iso-db)
```

Rules:
- `iso-frontend` must NOT be reachable from `iso-api` or `iso-db`
- `iso-api` must only accept traffic from `iso-frontend`
- `iso-db` must only accept traffic from `iso-api`
- No cross-service traffic in unintended directions (api→frontend, db→api direct-bypass, etc.)

## What You'll Learn

- Multi-tier identity-based isolation using `toEndpoints` label selectors
- How Cilium translates label selectors to numeric identities and writes them to BPF policy maps
- Thinking about policy in terms of identities, not IP addresses
- The importance of the `endpointSelector` being on the DESTINATION, not the source

## Setup

```bash
bash setup.sh
```

Setup deploys three pods and three services. No network policies are installed.

## Task

Write and apply three `CiliumNetworkPolicy` resources:

1. **`iso-frontend-policy`** in `dojo-cilium`
   - endpointSelector: `app=iso-frontend`
   - Allow ingress from: nobody (empty ingress = all denied once policy selected)
   - Allow egress to: `app=iso-api` on port 8081

2. **`iso-api-policy`** in `dojo-cilium`
   - endpointSelector: `app=iso-api`
   - Allow ingress from: `app=iso-frontend` on port 8081
   - Allow egress to: `app=iso-db` on port 8082

3. **`iso-db-policy`** in `dojo-cilium`
   - endpointSelector: `app=iso-db`
   - Allow ingress from: `app=iso-api` on port 8082
   - No egress rules needed (db doesn't initiate connections)

Apply all three and run `verify.sh`.

## Note on Policy Naming

The verifier checks for exact policy names: `iso-frontend-policy`, `iso-api-policy`, `iso-db-policy`.
