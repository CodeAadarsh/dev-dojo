# Challenge 03 — FQDN-Based Egress Policy

## Scenario

A pod in the `dojo-cilium` namespace needs to make outbound HTTPS calls to `example.com`. The IP addresses of `example.com` change over time and you can't use a static CIDR block. You must use Cilium's FQDN-based egress policy, which intercepts DNS responses to track IPs dynamically.

## What You'll Learn

- The `toFQDNs` selector in CiliumNetworkPolicy
- How Cilium's DNS proxy intercepts DNS responses to populate dynamic IP sets
- The difference between `matchName` (exact hostname) and `matchPattern` (wildcard/regex)
- Why FQDN policies are preferable to `toCIDR` for external services with dynamic IPs

## Setup

```bash
bash setup.sh
```

Setup deploys:
- `fqdn-client` pod labeled `app=fqdn-client` in `dojo-cilium`
- A base `CiliumNetworkPolicy` that allows DNS egress (port 53/UDP) but denies all other egress

## Task

Create a `CiliumNetworkPolicy` named `fqdn-allow-example` in `dojo-cilium` that:
1. Selects pods labeled `app=fqdn-client`
2. Allows egress to `example.com` using `toFQDNs` with `matchName`
3. Restricts the egress to port 443/TCP

Apply the policy, then run `verify.sh`.

## Example Policy Structure

```yaml
apiVersion: "cilium.io/v2"
kind: CiliumNetworkPolicy
metadata:
  name: fqdn-allow-example
  namespace: dojo-cilium
spec:
  endpointSelector:
    matchLabels:
      app: fqdn-client
  egress:
  - toFQDNs:
    - matchName: "example.com"
    toPorts:
    - ports:
      - port: "443"
        protocol: TCP
  # You also need to allow DNS resolution
  - toEndpoints:
    - matchLabels:
        k8s:io.kubernetes.pod.namespace: kube-system
        k8s-app: kube-dns
    toPorts:
    - ports:
      - port: "53"
        protocol: UDP
```

## Note on DNS Proxy

Cilium intercepts DNS queries/responses to map hostnames to IPs. The DNS proxy is transparent — the pod's DNS resolution works normally. Without the DNS egress rule, the pod can't resolve hostnames at all, so FQDN policy enforcement requires DNS access.
