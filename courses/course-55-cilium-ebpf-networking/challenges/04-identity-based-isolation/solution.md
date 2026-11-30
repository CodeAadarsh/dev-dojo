# Solution — Identity-Based Service Isolation

## Explanation

Cilium's identity model uses numeric identities derived from endpoint labels. When you write `fromEndpoints: [{matchLabels: {app: iso-frontend}}]`, Cilium:

1. Looks up all `CiliumIdentity` CRs matching `app=iso-frontend`
2. Gets their numeric identity IDs (e.g., 12345)
3. Writes `{src_identity: 12345, port: 8081, proto: TCP} → allow` into the iso-api endpoint's BPF policy map
4. The TC ingress BPF program on iso-api's veth does an O(1) hash lookup and returns `TC_ACT_OK`

This is fundamentally different from IP-based policy: pod restarts don't change the identity, so the policy survives rolling restarts without updates.

## Working Policies

```yaml
---
apiVersion: "cilium.io/v2"
kind: CiliumNetworkPolicy
metadata:
  name: iso-frontend-policy
  namespace: dojo-cilium
spec:
  endpointSelector:
    matchLabels:
      app: iso-frontend
  # No ingress rules: all ingress is denied (default deny when policy selects endpoint)
  egress:
  - toEndpoints:
    - matchLabels:
        app: iso-api
    toPorts:
    - ports:
      - port: "8081"
        protocol: TCP
  # Allow DNS
  - toEndpoints:
    - matchLabels:
        k8s:io.kubernetes.pod.namespace: kube-system
        k8s-app: kube-dns
    toPorts:
    - ports:
      - port: "53"
        protocol: UDP

---
apiVersion: "cilium.io/v2"
kind: CiliumNetworkPolicy
metadata:
  name: iso-api-policy
  namespace: dojo-cilium
spec:
  endpointSelector:
    matchLabels:
      app: iso-api
  ingress:
  - fromEndpoints:
    - matchLabels:
        app: iso-frontend
    toPorts:
    - ports:
      - port: "8081"
        protocol: TCP
  egress:
  - toEndpoints:
    - matchLabels:
        app: iso-db
    toPorts:
    - ports:
      - port: "8082"
        protocol: TCP
  - toEndpoints:
    - matchLabels:
        k8s:io.kubernetes.pod.namespace: kube-system
        k8s-app: kube-dns
    toPorts:
    - ports:
      - port: "53"
        protocol: UDP

---
apiVersion: "cilium.io/v2"
kind: CiliumNetworkPolicy
metadata:
  name: iso-db-policy
  namespace: dojo-cilium
spec:
  endpointSelector:
    matchLabels:
      app: iso-db
  ingress:
  - fromEndpoints:
    - matchLabels:
        app: iso-api
    toPorts:
    - ports:
      - port: "8082"
        protocol: TCP
```

## Verifying Isolation

```bash
# frontend → api should work
kubectl exec -n dojo-cilium iso-frontend -- nc -z iso-api 8081 && echo "OK"

# frontend → db should be blocked
kubectl exec -n dojo-cilium iso-frontend -- nc -z iso-db 8082 -w 3 || echo "BLOCKED (expected)"

# api → db should work
kubectl exec -n dojo-cilium iso-api -- nc -z iso-db 8082 && echo "OK"

# db → api should be blocked
kubectl exec -n dojo-cilium iso-db -- nc -z iso-api 8081 -w 3 || echo "BLOCKED (expected)"
```

## Inspect the BPF Policy Maps

```bash
# Get the endpoint ID for iso-api
API_EP=$(kubectl -n kube-system exec ds/cilium -- cilium endpoint list | grep iso-api | awk '{print $1}')

# Show the policy map for iso-api
kubectl -n kube-system exec ds/cilium -- cilium bpf policy get $API_EP
# Should show entry for iso-frontend's identity → allowed on port 8081
```
