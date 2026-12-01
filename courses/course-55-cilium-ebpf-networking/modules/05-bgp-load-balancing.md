# BGP & Load Balancing: BGP Control Plane, LB-IPAM, and L2 Announcements

> **Module 05 · Course 55** — On bare-metal and on-premises clusters, there is no cloud load balancer to provision. Cilium solves this with an integrated BGP control plane (speaks BGP with your upstream routers), LB-IPAM (allocates VIPs from your on-prem IP pools), and L2 announcements (ARP/NDP for simple flat-network setups). This module covers the full stack from IP allocation to route advertisement.

---

## The Bare Metal Load Balancing Problem

In a managed cloud (EKS, GKE, AKS), `kubectl expose --type=LoadBalancer` triggers the cloud controller manager to provision a cloud LB with an external IP. On bare metal, there is no cloud controller — `type: LoadBalancer` Services sit in `Pending` forever.

Traditional solutions: MetalLB (ARP announcements or BGP), or external Nginx/HAProxy. Cilium ≥ 1.13 replaces both with a built-in BGP control plane and LB-IPAM implementation.

---

## LB-IPAM: IP Pool Management

`CiliumLoadBalancerIPPool` defines a pool of VIPs that Cilium can allocate to `LoadBalancer` Services:

```yaml
apiVersion: "cilium.io/v2alpha1"
kind: CiliumLoadBalancerIPPool
metadata:
  name: production-pool
spec:
  blocks:
  - cidr: "192.168.100.0/24"    # 254 usable VIPs
  - start: "10.100.200.10"      # range syntax
    stop:  "10.100.200.50"
  serviceSelector:               # optional: only allocate to matching services
    matchLabels:
      team: payments
```

When a `type: LoadBalancer` Service is created:
1. Cilium's operator watches the Service
2. Selects a free IP from the pool matching the service's labels
3. Writes the allocated IP to `service.status.loadBalancer.ingress[0].ip`
4. The Service now has an external IP — but it's not reachable until advertised

```bash
kubectl get svc payments-api
# NAME          TYPE           CLUSTER-IP    EXTERNAL-IP      PORT(S)
# payments-api  LoadBalancer   10.96.100.1   192.168.100.10   8080:31234/TCP

kubectl get ciliumloadbalancerippools
kubectl describe ciliumloadbalancerippools production-pool
```

---

## BGP Control Plane

`CiliumBGPPeeringPolicy` configures cilium-agent to speak BGP with upstream routers:

```yaml
apiVersion: "cilium.io/v2alpha1"
kind: CiliumBGPPeeringPolicy
metadata:
  name: rack-01
spec:
  nodeSelector:                  # apply to nodes matching this selector
    matchLabels:
      rack: "01"
  virtualRouters:
  - localASN: 65001              # this node's BGP AS number
    exportPodCIDR: true          # advertise PodCIDR routes
    serviceSelector:
      matchExpressions:
      - {key: "someblacklist", operator: DoesNotExist}
    neighbors:
    - peerAddress: "192.168.1.1/32"   # upstream router IP
      peerASN: 65000
      eBGPMultihop: false
      connectRetryTimeSeconds: 120
      holdTimeSeconds: 90
      keepAliveTimeSeconds: 30
      gracefulRestart:
        enabled: true
        restartTimeSeconds: 120
      families:
      - afi: ipv4
        safi: unicast
        advertisements:
          matchLabels:
            advertise: "bgp"     # only advertise services with this label
```

When the BGP session is established:
1. Each Cilium node advertises its PodCIDR to the router (if `exportPodCIDR: true`)
2. VIPs from `CiliumLoadBalancerIPPool` are advertised as /32 host routes
3. The upstream router installs these routes and load-balances across nodes via ECMP

```bash
# Check BGP session state
kubectl get ciliumbgppeeringpolicies

# Check peer status (requires Cilium CLI ≥ 0.15)
cilium bgp peers

# Check advertised routes
cilium bgp routes
```

**ECMP at the Router Level**

With BGP, all nodes advertise the same VIP. The upstream router installs all paths (ECMP). Incoming traffic is distributed at the router level across nodes. Each node's Cilium then DSR-redirects to the correct backend if needed.

```
              Internet
                 │
         BGP router (ECMP)
        /         |         \
   node-1      node-2      node-3
 (all three advertise 192.168.100.10/32)
        \         |         /
         Cilium LB (per node)
                 │
            backends (any node)
```

---

## BGP Attributes and Service Annotation

Control BGP advertisement at the Service level:

```yaml
apiVersion: v1
kind: Service
metadata:
  name: payments-api
  annotations:
    service.beta.kubernetes.io/aws-load-balancer-type: "none"   # ignore cloud LB
    io.cilium/bgp-virtual-router.65001: "local-pref=200"        # set BGP local-pref
spec:
  type: LoadBalancer
  loadBalancerClass: io.cilium/bgp-control-plane
```

The annotation `io.cilium/bgp-virtual-router.<ASN>` lets you control per-service BGP attributes: `local-pref`, `med`, `communities`.

---

## L2 Announcements (ARP / NDP)

For simpler flat-network environments (no BGP routers), Cilium ≥ 1.14 supports L2 announcements: one node "wins" a VIP and responds to ARP requests for it. This is equivalent to MetalLB in ARP mode.

```yaml
apiVersion: "cilium.io/v2alpha1"
kind: CiliumL2AnnouncementPolicy
metadata:
  name: l2-announce-all-services
spec:
  serviceSelector:
    matchExpressions:
    - {key: "io.kubernetes.service.namespace", operator: Exists}
  nodeSelector:
    matchLabels:
      kubernetes.io/os: linux
  interfaces:
  - eth0
  externalIPs: false         # don't announce externalIPs (only LB IPs)
  loadBalancerIPs: true
```

**Leader election**: Multiple nodes might receive ARP requests for the same VIP. Cilium uses a Lease-based leader election (via `CiliumNodeConfig`) to designate a single node as ARP responder for each VIP. If the leader fails, another node takes over after the lease TTL (default 15s).

```bash
kubectl get ciliuml2announcementpolicies
kubectl get ciliuml2announcements    # view active announcements + which node owns each VIP
```

---

## Direct Server Return (DSR)

By default, Cilium's LB handles the return path through the LB node (like IPVS masquerade). With DSR, backends respond directly to clients — the LB node handles only the ingress direction.

```yaml
# Helm value
loadBalancer:
  mode: dsr
  dsrDispatch: geneve   # or opt (IP options), ipip
```

DSR reduces LB node bandwidth by eliminating return traffic. The tradeoff: DSR requires the backend node to know the original client IP (embedded in the outer packet). Cilium uses Geneve or IP options to carry the original source IP/port in the outer header.

Requirements:
- All nodes must run Cilium (not mixed CNI)
- NIC must support the tunnel mode (Geneve is software; IP options can be hardware-offloaded)
- `kubeProxyReplacement: true`

---

## NodePort and HostPort

With `kubeProxyReplacement: true`, Cilium handles NodePort entirely in BPF:

```
Client → node:30080 (NodePort)
   │
   ▼
XDP program (or TC ingress on node's NIC)
   │
   │ hash(client_src_ip, client_src_port) → backend selection
   ▼
Direct redirect to backend pod (via BPF redirect)
```

NodePort with DSR: the backend pod receives packets with the original client source IP. No SNAT.

HostPort (pod.spec.hostPort) is also handled by Cilium BPF — no iptables DNAT rules.

---

## Key Takeaways

- `CiliumLoadBalancerIPPool` replaces the cloud controller manager for IP allocation on bare metal.
- `CiliumBGPPeeringPolicy` turns each Cilium node into a BGP speaker, advertising PodCIDRs and VIPs to upstream routers.
- L2 announcements (ARP) are for flat networks without BGP; Cilium handles leader election to avoid duplicate responders.
- DSR mode routes return traffic directly from backends to clients, reducing load on the LB nodes.
- All of NodePort, HostPort, and LoadBalancer VIPs are handled by BPF programs in `kubeProxyReplacement` mode — no iptables rules are involved.
