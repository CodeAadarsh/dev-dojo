# Solution — FQDN-Based Egress Policy

## Working Policy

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
  # Allow HTTPS to example.com by FQDN
  - toFQDNs:
    - matchName: "example.com"
    toPorts:
    - ports:
      - port: "443"
        protocol: TCP

  # Allow DNS resolution (required for FQDN policy to function)
  - toEndpoints:
    - matchLabels:
        k8s:io.kubernetes.pod.namespace: kube-system
        k8s-app: kube-dns
    toPorts:
    - ports:
      - port: "53"
        protocol: UDP
      - port: "53"
        protocol: TCP
```

## How FQDN Policy Works

1. `fqdn-client` pod makes a DNS query: `A example.com?`
2. Cilium's DNS proxy intercepts the query (transparent to the pod)
3. The DNS response comes back: `example.com -> 93.184.216.34`
4. Cilium extracts the IP and adds it to the FQDN BPF map: `{93.184.216.34 → allowed}`
5. When the pod connects to `93.184.216.34:443`, the TC egress BPF program finds it in the FQDN map and allows it

If the IP changes (CDN rotation), the next DNS query updates the FQDN map automatically. The old IP is held until its TTL expires.

## Testing

```bash
# Should now work (200 OK)
kubectl exec -n dojo-cilium fqdn-client -- curl -sk -o /dev/null -w "%{http_code}" https://example.com

# Should still be blocked (no policy for google.com)
kubectl exec -n dojo-cilium fqdn-client -- curl -sk --connect-timeout 5 https://google.com || echo "blocked"

# See the DNS proxy cache
kubectl -n kube-system exec ds/cilium -- cilium bpf egress list | grep example.com
```

## matchName vs matchPattern

- `matchName: "example.com"` — exact hostname match only
- `matchName: "*.example.com"` — wildcard: any subdomain of example.com
- `matchPattern: ".*\\.example\\.com"` — regex: more flexible matching

Use `matchPattern` for domains with dynamic subdomains (CDNs, managed services).
