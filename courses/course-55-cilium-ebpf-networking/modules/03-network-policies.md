# Network Policies: L3/L4/L7, FQDN, Identity, and toServices

> **Module 03 · Course 55** — Cilium's network policy model extends Kubernetes NetworkPolicy with L7 HTTP/gRPC rules, FQDN-based egress control, label-identity selectors, and service-aware toServices. This module covers the full policy grammar and the BPF mechanisms that enforce it.

---

## CiliumNetworkPolicy vs Standard NetworkPolicy

Kubernetes `NetworkPolicy` works at L3/L4 only: you can allow/deny based on pod selectors, namespace selectors, IP blocks, and ports. It has no concept of HTTP methods, DNS names, or Kafka topics.

`CiliumNetworkPolicy` (CNP) is a Cilium CRD that extends the standard model:

| Feature | NetworkPolicy | CiliumNetworkPolicy |
|---------|--------------|---------------------|
| L3 (IP/CIDR) | Yes | Yes |
| L4 (port/proto) | Yes | Yes |
| L7 HTTP | No | Yes |
| L7 Kafka | No | Yes |
| L7 DNS | No | Yes |
| FQDN egress | No | Yes |
| Label identity | Yes (basic) | Yes (extended) |
| toServices | No | Yes |
| Cluster-scoped | No | Yes (via CCNP) |

Cilium also fully implements standard `NetworkPolicy` for compatibility with existing tooling.

---

## Policy Grammar Overview

```yaml
apiVersion: "cilium.io/v2"
kind: CiliumNetworkPolicy
metadata:
  name: example-policy
  namespace: dojo-cilium
spec:
  endpointSelector:          # selects which pods this policy applies TO
    matchLabels:
      app: frontend

  ingress:                   # rules for traffic INTO the selected pods
  - fromEndpoints:           # allow from pods with these labels (same cluster)
    - matchLabels:
        app: api-gateway
    toPorts:
    - ports:
      - port: "8080"
        protocol: TCP
      rules:
        http:                # L7 HTTP rules
        - method: GET
          path: "/api/.*"

  egress:                    # rules for traffic OUT OF the selected pods
  - toFQDNs:                 # allow egress to this DNS name
    - matchName: "api.stripe.com"
    toPorts:
    - ports:
      - port: "443"
        protocol: TCP
```

A CNP can have both `ingress` and `egress` sections. Within each section, there can be multiple rules; a packet is allowed if it matches *any* rule.

---

## L3: IP and CIDR Policies

**fromCIDR / toCIDR**

Allow traffic from/to IP ranges. Used for external traffic that doesn't have a Cilium identity:

```yaml
ingress:
- fromCIDR:
  - "10.0.0.0/8"       # allow from RFC1918 private space
  - "172.20.0.0/14"
```

**fromCIDRSet / toCIDRSet**

Same as above but supports `except` to carve out subnets:

```yaml
egress:
- toCIDRSet:
  - cidr: "10.0.0.0/8"
    except:
    - "10.96.0.0/12"   # block access to ClusterIP range
```

**fromEndpoints / toEndpoints**

This is the primary selector for pod-to-pod traffic. It matches by endpoint labels (pod labels + namespace labels):

```yaml
ingress:
- fromEndpoints:
  - matchLabels:
      k8s:io.kubernetes.pod.namespace: payments   # only pods in the payments namespace
      app: checkout
```

Cilium translates label selectors to numeric identities and writes them into the endpoint's BPF policy map. No IP addresses involved.

---

## L4: Port and Protocol Rules

Port rules attach to `fromEndpoints`, `fromCIDR`, or other selectors:

```yaml
ingress:
- fromEndpoints:
  - matchLabels:
      app: worker
  toPorts:
  - ports:
    - port: "8080"
      protocol: TCP
    - port: "9090"
      protocol: TCP
```

**Port ranges** (Cilium ≥ 1.14):

```yaml
toPorts:
- ports:
  - port: "30000"
    endPort: 32767
    protocol: TCP
```

**UDP**:

```yaml
toPorts:
- ports:
  - port: "53"
    protocol: UDP
```

---

## L7: HTTP Rules

L7 HTTP enforcement works via Envoy proxy. When a CNP contains HTTP rules, Cilium redirects matching flows through an in-process Envoy instance. This adds ~50–200µs latency but enables method/path/header-level enforcement.

```yaml
ingress:
- fromEndpoints:
  - matchLabels:
      app: api-gateway
  toPorts:
  - ports:
    - port: "8080"
      protocol: TCP
    rules:
      http:
      - method: GET
        path: "/api/users/.*"   # regex supported
      - method: POST
        path: "/api/users"
        headers:
        - "X-Request-From: internal"
```

**Key semantics:**
- Rules within an `http` list are ORed: a request matches if it satisfies *any* rule
- `method` is the HTTP method (GET, POST, PUT, DELETE, PATCH, HEAD, OPTIONS)
- `path` is a regex anchored at the start of the path
- `headers` is a list of exact `key: value` matches

**Deny by default at L7**: once a port has any HTTP rules, all HTTP requests on that port are denied unless a rule explicitly allows them. A GET to `/admin` with no matching rule is dropped.

**Hubble shows L7 decisions**:

```bash
hubble observe --protocol http --verdict DROPPED
# time="..." source="default/api-gateway" destination="default/backend:8080"
# HTTP/1.1 POST /admin → DROPPED: policy-deny
```

---

## L7: Kafka and DNS

**Kafka**:

```yaml
toPorts:
- ports:
  - port: "9092"
    protocol: TCP
  rules:
    kafka:
    - role: produce
      topic: "payments"      # only allow produce to the payments topic
    - role: consume
      topic: "payments"
```

**DNS visibility** (not enforcement, just L7 visibility):

```yaml
toPorts:
- ports:
  - port: "53"
    protocol: UDP
  rules:
    dns:
    - matchName: "*.svc.cluster.local"
    - matchPattern: "*"       # capture all DNS queries for Hubble
```

---

## FQDN-Based Policies

FQDN policies allow egress to domain names, not IP addresses. This solves the problem of cloud services that use dynamic IPs (CDNs, managed APIs) where CIDR-based policies become unmaintainable.

```yaml
egress:
- toFQDNs:
  - matchName: "api.stripe.com"        # exact hostname
  - matchName: "*.amazonaws.com"       # wildcard (Cilium ≥ 1.11)
  - matchPattern: ".*\\.google\\.com"  # regex
  toPorts:
  - ports:
    - port: "443"
      protocol: TCP
```

**How it works internally:**

1. Cilium injects a DNS proxy between the pod and CoreDNS
2. When a pod queries `api.stripe.com`, the DNS proxy intercepts the response
3. Cilium extracts the returned IPs and adds them to a `toFQDNs` BPF map keyed by policy identity
4. The TC egress BPF program checks this map for outgoing connections

Important: FQDN policies require DNS proxy to be enabled (default in Cilium ≥ 1.9). The policy takes effect after the first DNS resolution — the first connection may fail if the pod connects before resolving.

**TTL and stale IPs**: Cilium holds IPs for `fqdnProxyResponseMaxDelay` (default 100ms) + DNS TTL. If a CDN rotates IPs faster than the TTL, some connections fail. Use `toCIDR` for high-churn CDN egress.

---

## toServices: Service-Aware Policies

`toServices` allows egress to Kubernetes Services by name, decoupled from the backend IPs:

```yaml
egress:
- toServices:
  - k8sService:
      serviceName: payments-api
      namespace: payments
  toPorts:
  - ports:
    - port: "8080"
      protocol: TCP
```

This is semantically different from using the ClusterIP in `toCIDR`:
- It follows service renames and IP changes automatically
- It works in environments where the ClusterIP range isn't known at policy-write time
- It's the correct pattern for cross-namespace service access

---

## CiliumClusterwideNetworkPolicy

A cluster-scoped variant that applies to pods across all namespaces. Useful for baseline policies:

```yaml
apiVersion: "cilium.io/v2"
kind: CiliumClusterwideNetworkPolicy
metadata:
  name: allow-kube-dns
spec:
  endpointSelector: {}        # selects ALL endpoints in the cluster
  egress:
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

---

## Identity Resolution Under the Hood

When you write `fromEndpoints: [{matchLabels: {app: api}}]`, Cilium translates this:

1. Watch all `CiliumEndpoint` CRs with label `app=api`
2. For each, extract its numeric identity from `CiliumIdentity`
3. Write entries to the endpoint's BPF policy map:
   ```
   key:   {identity: 12345, port: 8080, proto: TCP, dir: INGRESS}
   value: {allow: true, proxy_port: 0}
   ```
4. The TC ingress BPF program on the target's veth looks up `{src_identity, dst_port, proto}` and returns `TC_ACT_OK` or `TC_ACT_SHOT`

For L7 rules, `proxy_port` is non-zero — the BPF program redirects to Envoy via `TC_ACT_REDIRECT` to `lo:proxy_port` before the packet reaches the destination socket.

---

## Common Policy Patterns

**Default deny all ingress**:

```yaml
spec:
  endpointSelector: {}
  ingress: []              # empty ingress = deny all ingress
```

**Allow intra-namespace only**:

```yaml
spec:
  endpointSelector: {}
  ingress:
  - fromEndpoints:
    - matchLabels:
        k8s:io.kubernetes.pod.namespace: "my-namespace"
```

**Allow health checks from kubelet**:

```yaml
spec:
  endpointSelector: {}
  ingress:
  - fromEntities:
    - host               # the node running this pod
    toPorts:
    - ports:
      - port: "8080"
        protocol: TCP
```

`fromEntities` is a Cilium extension: `host`, `remote-node`, `world`, `cluster`.

---

## Key Takeaways

- CiliumNetworkPolicy extends standard NetworkPolicy with L7 HTTP/Kafka/DNS rules, FQDN-based egress, and service-aware selectors.
- L7 enforcement routes through an embedded Envoy proxy; a port with any L7 rule defaults-deny all requests that don't match.
- FQDN policies intercept DNS responses to resolve dynamic IPs at runtime; they require DNS proxy.
- Policy is enforced by BPF map lookups on the endpoint's veth. Identity-keyed entries mean pod restarts don't invalidate rules.
- `toServices` is preferable to `toCIDR` for in-cluster service access because it tracks service changes automatically.

## Debugging Network Policies

| Symptom | Likely cause | Fix |
|---------|-------------|-----|
| Traffic is dropped but Hubble shows no `POLICY_DENIED` flows | `policyEnforcementMode` is `never`; policy enforcement is globally disabled | Set `policyEnforcementMode: default` or `always` and restart cilium-agent |
| L7 HTTP rule blocks all traffic on the port even for matching requests | A missing explicit `allow` rule; L7 rules default-deny all unmatched requests on the port | Ensure every HTTP method/path combination the app needs has a matching rule |
| FQDN policy allows the first connection to fail | DNS proxy not yet populated with IPs; pod connected before resolving the domain | Add a DNS pre-warm step (resolve the FQDN before making the connection) or rely on retry logic |
| `fromEndpoints` selector matches zero endpoints | Label selector references a pod label that doesn't exist or uses wrong key format | Use `hubble observe --verdict DROPPED` to identify source identity; verify label key with `kubectl get pod -L app` |
| Pod can reach all namespace peers after applying deny-all ingress | Standard `NetworkPolicy` with `ingress: []` only applies to the standard policy model; Cilium also needs a CNP if using Cilium-specific features | Apply the deny-all as a `CiliumNetworkPolicy` with `ingress: []`; check `policyEnforcementMode` |
| `toServices` doesn't restrict access when service is renamed | The `k8sService.serviceName` in the policy still references the old name | Update the `toServices` entry to use the new service name |
| Cross-namespace policy blocks traffic despite correct `fromEndpoints` | Namespace label is missing from the selector; `k8s:io.kubernetes.pod.namespace` key must be exact | Verify namespace label with `kubectl get ns <name> --show-labels` and update the `matchLabels` entry |

### Diagnose each

```bash
# See all flows dropped by policy in a namespace
hubble observe --verdict DROPPED --namespace <namespace>

# Identify which identity a pod has
kubectl -n kube-system exec ds/cilium -- cilium identity get \
  $(kubectl get pod <pod-name> -n <ns> -o jsonpath='{.metadata.labels}')

# Inspect the BPF policy map for a specific endpoint
kubectl -n kube-system exec ds/cilium -- \
  cilium bpf policy get $(cilium endpoint list | grep <pod-ip> | awk '{print $1}')

# Check if DNS proxy is active and resolving the FQDN
kubectl -n kube-system exec ds/cilium -- \
  cilium bpf fqdn cache list | grep <fqdn>
```

## Checkpoint

You're ready for the next module when you can, without looking anything up:

1. Explain the difference between `CiliumNetworkPolicy` and standard Kubernetes `NetworkPolicy` and name three features the standard API lacks.
2. Write a CNP that allows only GET requests to `/api/.*` from pods with `app=api-gateway` on port 8080.
3. Explain what happens when a port with an L7 HTTP rule receives a request that doesn't match any rule (the default-deny behavior).
4. Explain how FQDN-based policies work internally (DNS proxy, BPF map) and name the failure mode where the first connection still gets dropped.
5. Explain the difference between `fromEndpoints`, `fromCIDR`, and `fromEntities`, and give the correct selector for allowing kubelet health checks from the host.
6. Describe how Cilium translates a `fromEndpoints: [{app: checkout}]` selector into BPF map entries and explain why pod restarts don't invalidate the policy.
7. Explain what `CiliumClusterwideNetworkPolicy` is used for and write the YAML needed to allow all pods to reach CoreDNS for DNS resolution.
8. Explain how `toServices` differs from `toCIDR` with the ClusterIP and describe two scenarios where `toServices` is essential.
9. Describe how Hubble's `--verdict DROPPED` output helps you identify which policy rule is blocking a connection.

➡ Next: Module 4 — Hubble Observability
