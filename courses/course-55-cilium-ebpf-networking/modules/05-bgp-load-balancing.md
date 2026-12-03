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

## Debugging BGP & Load Balancing

| Symptom | Likely cause | Fix |
|---------|-------------|-----|
| `LoadBalancer` Service stuck in `Pending`; no external IP allocated | No `CiliumLoadBalancerIPPool` created, or pool's `serviceSelector` doesn't match the service | Create a pool or relax the selector; check `kubectl describe ciliumloadbalancerippools` |
| BGP session won't establish; stays in `Active` or `Idle` | Peer ASN or peer address wrong; firewall blocking TCP 179; `eBGPMultihop` misconfigured for multi-hop topology | Verify `cilium bgp peers`; check firewall rules for TCP 179 on both sides |
| VIP is allocated but not reachable from outside the cluster | BGP session is up but VIP is not being advertised; `serviceSelector` on the virtual router excludes the service | Add the required label to the service or adjust the virtual router `serviceSelector` |
| ARP announcements work but traffic goes to wrong node | Multiple nodes are responding to ARP for the same VIP; leader election not configured | Verify `kubectl get ciliuml2announcements` to see which node owns each VIP; check Lease objects |
| DSR mode: backends receive packets with wrong source IP | DSR dispatch mode (`geneve` or `opt`) is not supported by the NIC or is misconfigured | Verify DSR dispatch mode matches the NIC capabilities; check cilium-agent logs for DSR errors |
| NodePort traffic load-balances unevenly | Consistent hashing by source IP causes hot spots when clients are behind a single NAT IP | Switch to `loadBalancer.algorithm: maglev` for more even distribution |
| VIP advertisement stops after cilium-agent restart | BGP session uses non-graceful restart; router removes the route immediately on session reset | Enable `gracefulRestart.enabled: true` in the `CiliumBGPPeeringPolicy` neighbor config |

### Diagnose each

```bash
# Check all IP pool allocations and remaining capacity
kubectl get ciliumloadbalancerippools
kubectl describe ciliumloadbalancerippools <pool-name>

# Check BGP session state for all nodes
cilium bgp peers

# Check which routes are being advertised
cilium bgp routes

# Check L2 announcement leader for each VIP
kubectl get ciliuml2announcements -A

# Verify Service has received an external IP from the pool
kubectl get svc <svc-name> -o jsonpath='{.status.loadBalancer.ingress}'
```

## Checkpoint

You're ready for the next module when you can, without looking anything up:

1. Explain the bare-metal load balancing problem and describe what happens to a `type: LoadBalancer` Service on a cluster with no cloud controller.
2. Describe what `CiliumLoadBalancerIPPool` does and explain the role of `serviceSelector` in controlling which services receive IPs from a pool.
3. Explain what `exportPodCIDR: true` in a `CiliumBGPPeeringPolicy` does and why the upstream router needs this information.
4. Explain how ECMP at the router level distributes traffic across Cilium nodes advertising the same VIP via BGP.
5. Describe the difference between L2 announcements (ARP) and BGP advertisement for VIPs, and give the scenario where each is appropriate.
6. Explain how Cilium's leader election for L2 announcements works and what happens when the current leader node fails.
7. Explain what DSR mode (Direct Server Return) does to the return path and name the two requirements for enabling it.
8. Explain what `loadBalancerClass: io.cilium/bgp-control-plane` on a Service does and why it's needed in clusters with multiple LB controllers.

➡ Next: Module 6 — Multicluster Mesh
