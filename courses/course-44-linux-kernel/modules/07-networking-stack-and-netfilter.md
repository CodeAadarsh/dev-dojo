# Module 7: Networking Stack and Netfilter

In 2022, a production Kubernetes cluster at a payments company intermittently dropped ~0.1% of requests under load. The root cause was conntrack table exhaustion (`nf_conntrack_max` defaulting to 65536) combined with TIME_WAIT connections not expiring fast enough. The fix required `nf_conntrack_max = 1048576`, `net.netfilter.nf_conntrack_tcp_timeout_time_wait = 30`, and switching kube-proxy to IPVS mode. Zero understanding of conntrack made this a 3-day incident. This module traces every packet from NIC interrupt to socket buffer.

---

## RX Packet Path: NIC to Socket

```text
NIC Hardware
   |
   | 1. DMA: NIC writes packet bytes into pre-allocated ring buffer in RAM
   |         (driver provides rx_ring descriptors with DMA addresses)
   |
   v
Interrupt / NAPI Poll
   |
   | 2. NIC raises MSI-X interrupt (or legacy IRQ)
   |    Driver interrupt handler: acknowledge IRQ, schedule NAPI poll
   |    NAPI: net_rx_action() polls driver budget (default 64 packets)
   |          avoids interrupt storm at high PPS (interrupt fires once,
   |          then polling takes over until budget exhausted)
   |
   v
netif_receive_skb()  [net/core/dev.c]
   |
   | 3. sk_buff allocated; packet data pointed to (not copied)
   |    sk_buff: headroom (space to prepend headers), data, tail, end
   |    Protocol handlers invoked: 802.1q VLAN stripping, GRO/LRO coalescing
   |    XDP hook runs HERE if attached (before sk_buff allocation for XDP_DROP/REDIRECT)
   |
   v
ip_rcv()  [net/ipv4/ip_input.c]
   |
   | 4. Netfilter NF_INET_PRE_ROUTING hook fires
   |    (iptables PREROUTING table: nat, mangle, raw)
   |    conntrack: nf_conntrack_in() assigns connection state
   |    DNAT: kube-proxy rules redirect ClusterIP → PodIP
   |
   v
Routing Decision  [ip_route_input()]
   |
   +-- Local delivery (dst = this host's IP)?
   |      ip_local_deliver()
   |      NF_INET_LOCAL_IN (INPUT chain)
   |      tcp_v4_rcv() / udp_rcv()
   |      → socket receive buffer (sk_rcvbuf)
   |      → process blocked in recv() / epoll wakes up
   |
   +-- Forward (dst = another host)?
         ip_forward()
         NF_INET_FORWARD (FORWARD chain)
         NF_INET_POST_ROUTING (POSTROUTING chain)
         → SNAT/masquerade if leaving to external network
         → ip_output() → driver → NIC TX ring

Locally-generated packets (send path):
  socket send() → tcp_sendmsg() → ip_output()
  NF_INET_LOCAL_OUT (OUTPUT chain)
  NF_INET_POST_ROUTING (POSTROUTING chain)
  → neighbour (ARP) → dev_queue_xmit() → NIC TX
```

---

## Netfilter Hook Points and iptables Tables

```text
Packet origin: WIRE                    Packet origin: LOCAL PROCESS
       |                                        |
       v                                        v
  PREROUTING                              OUTPUT chain
  (raw, mangle, nat)                      (raw, mangle, nat, filter)
       |                                        |
       v                                        |
  Routing Decision ◄──────────────────────────►|
       |                                        |
       +──── Local? ──→ INPUT chain ──→ PROCESS
       |               (mangle, filter)
       |
       +──── Forward? ──→ FORWARD chain ──→ POSTROUTING
                          (mangle, filter)       |
                                                 v
                                           Routing Decision
                                                 |
                                                 v
                                           POSTROUTING
                                           (mangle, nat)
                                                 |
                                                 v
                                              WIRE

Where Kubernetes iptables rules live:
  PREROUTING → nat table:
    KUBE-SERVICES chain → KUBE-SVC-* → KUBE-SEP-* (endpoint DNAT)
    ClusterIP:Port → PodIP:TargetPort

  POSTROUTING → nat table:
    KUBE-POSTROUTING → MASQUERADE (SNAT for pod-to-external traffic)

  FORWARD → filter table:
    KUBE-FORWARD chain → ACCEPT for tracked connections
```

```bash
# View kube-proxy iptables rules
docker exec kind-control-plane \
  iptables -t nat -L KUBE-SERVICES --line-numbers | head -20

# See DNAT rules for a specific service
docker exec kind-control-plane \
  iptables -t nat -L KUBE-SVC-TCOU7JCQXEZGVUNU -n --line-numbers
```

```
Chain KUBE-SVC-TCOU7JCQXEZGVUNU (1 references)
num  target     prot opt source         destination
1    KUBE-SEP-X  all  --  0.0.0.0/0    0.0.0.0/0  /* default/nginx */ statistic mode random probability 0.33333
2    KUBE-SEP-Y  all  --  0.0.0.0/0    0.0.0.0/0  /* default/nginx */ statistic mode random probability 0.50000
3    KUBE-SEP-Z  all  --  0.0.0.0/0    0.0.0.0/0  /* default/nginx */
```

The `statistic mode random probability` implements approximate round-robin: first SEP has 1/3 probability, second has 1/2 of remaining (= 1/3), third gets the rest (1/3). This breaks under long-lived connections (gRPC streams) since conntrack locks in one endpoint for the connection lifetime.

---

## conntrack: Connection State Machine

conntrack is the kernel's connection tracking table. It maps 5-tuples to connection states and is required for stateful DNAT (so reply packets get reverse-NATed back to the original ClusterIP).

```text
5-tuple: { src_ip, dst_ip, protocol, src_port, dst_port }
         e.g. { 10.0.0.5, 10.96.0.1, TCP, 48234, 80 }
                   pod       ClusterIP

conntrack entry after DNAT:
  ORIGINAL: { 10.0.0.5, 10.96.0.1, TCP, 48234, 80  }
  REPLY:    { 10.0.0.9, 10.0.0.5,  TCP, 80,    48234 }  ← SNAT'd reply

TCP state machine in conntrack:
  SYN_SENT → SYN_RECV → ESTABLISHED → FIN_WAIT → CLOSE_WAIT → CLOSE → TIME_WAIT
  Each state has a timeout. TIME_WAIT default: 120s.
  At high connection rate, TIME_WAIT entries fill nf_conntrack_max.
```

```bash
# Check conntrack table size
docker exec kind-control-plane \
  sysctl net.netfilter.nf_conntrack_max net.netfilter.nf_conntrack_count

# View current connections (expensive, hold lock)
docker exec kind-control-plane \
  conntrack -L -p tcp --state ESTABLISHED 2>/dev/null | wc -l

# Watch conntrack insertions/drops
docker exec kind-control-plane \
  watch -n1 'conntrack -S 2>/dev/null | grep -E "insert|drop|error"'
```

```
insert=18234 insert_failed=0 drop=0 early_drop=0 error=0
```

`drop > 0` means packets are being silently dropped because the conntrack table is full — this appears as intermittent timeouts with no TCP RST, making it very difficult to diagnose from the application.

---

## sk_buff: The Kernel's Packet Buffer

`sk_buff` (socket buffer, `skb`) is the central data structure for packets. Understanding its layout explains zero-copy, header encapsulation efficiency, and GRO.

```text
sk_buff:
  ┌─────────────────────────────────────────────────────┐
  │  struct sk_buff (metadata)                           │
  │  head, data, tail, end (pointers into data buffer)   │
  │  len, data_len (total length, non-linear length)     │
  │  protocol, pkt_type, sk (owning socket)              │
  │  transport/network/mac header offsets                │
  └─────────────────────────────────────────────────────┘
            |
            v
  ┌─────────────────────────────────────────────────────┐
  │  Data Buffer (physically contiguous)                 │
  │  [headroom] [headers...] [payload...] [tailroom]     │
  │      ^           ^           ^              ^        │
  │    head         data        tail           end       │
  └─────────────────────────────────────────────────────┘

Encapsulation (adding headers, e.g. IP over Ethernet):
  skb_push(skb, ETH_HLEN) → moves data pointer into headroom
  memcpy ethernet header → no allocation needed

Decapsulation (stripping headers):
  skb_pull(skb, ETH_HLEN) → moves data pointer forward

For large packets: skb_shinfo(skb)->frags[] points to page fragments
  → scatter-gather DMA; no linear copy needed for TSO/GSO
```

---

## Network Namespaces and veth Pairs

Each Kubernetes pod runs in its own network namespace. The pod's eth0 is one end of a veth pair; the other end (vethXXXXXX) lives in the root namespace and is attached to a bridge (cbr0 for kubenet, or the CNI plugin's bridge).

```text
Pod (network namespace: ns1)                 Root namespace
  ┌─────────────────────────┐             ┌──────────────────────────────┐
  │  eth0 (10.244.0.5/24)  │◄──veth──────►│ veth123abc                  │
  │  lo (127.0.0.1)        │             │   │                          │
  └─────────────────────────┘             │   └──→ bridge: cbr0          │
                                          │           │                   │
Pod (network namespace: ns2)              │           │ (FDB: MAC→port)   │
  ┌─────────────────────────┐             │           │                   │
  │  eth0 (10.244.0.6/24)  │◄──veth──────►│ veth456def│                  │
  └─────────────────────────┘             │                              │
                                          │  eth0 (node: 192.168.1.10)  │
                                          └──────────────────────────────┘

Packet: pod1 (10.244.0.5) → pod2 (10.244.0.6)
  1. pod1 sends to eth0
  2. veth pair: TX on pod1 eth0 = RX on veth123abc in root ns
  3. bridge receives on veth123abc, looks up FDB for dst MAC
  4. bridge forwards to veth456def
  5. veth pair: TX on veth456def = RX on pod2 eth0
  (No ARP for same-node pod traffic: kernel routes; MAC is bridge's MAC)
```

```bash
# Create a veth pair
docker exec kind-control-plane \
  ip link add veth0 type veth peer name veth1

# Move one end to a new namespace
docker exec kind-control-plane bash -c \
  'ip netns add testns
   ip link set veth1 netns testns
   ip addr add 192.168.100.1/24 dev veth0
   ip netns exec testns ip addr add 192.168.100.2/24 dev veth1
   ip link set veth0 up
   ip netns exec testns ip link set veth1 up
   ip netns exec testns ping -c 2 192.168.100.1'
```

---

## NAPI and Interrupt Coalescing

```text
Traditional interrupt-per-packet (pre-NAPI):
  NIC → IRQ → handler → process 1 packet → return
  At 1 Mpps: 1M interrupts/sec → CPU spends 100% in interrupt context

NAPI (New API):
  NIC → IRQ fires ONCE → driver disables further NIC IRQs
  → schedules napi_poll() on softirq (NET_RX_SOFTIRQ)
  → poll loop: process up to budget (default 64) packets
  → if budget exhausted: yield (more packets pending)
  → if budget not exhausted: re-enable NIC IRQ

Budget tuning:
  /proc/sys/net/core/netdev_budget        # default 300 packets per softirq run
  /proc/sys/net/core/netdev_budget_usecs  # max time (default 2000µs)

Side effect: at very high PPS, softirq never finishes budget,
CPU core is consumed by ksoftirqd.
```

```bash
# Check softirq stats per CPU
docker exec kind-control-plane \
  grep -A 2 'NET_RX\|NET_TX' /proc/softirqs

# Per-NIC interrupt distribution
docker exec kind-control-plane \
  cat /proc/interrupts | grep -i eth
```

---

## XDP: Express Data Path

XDP (eXpress Data Path) attaches eBPF programs at the driver level, before `sk_buff` allocation. This makes drop/redirect decisions at wire speed.

```text
NIC DMA → (XDP program runs here, with raw packet bytes)
  |
  +── XDP_DROP:     packet freed immediately (firewall, DDoS mitigation)
  |
  +── XDP_REDIRECT: packet sent to another interface or CPU queue (load balancing)
  |                 (used by Cilium for inter-node routing)
  |
  +── XDP_TX:       hairpin: bounce packet back out same NIC
  |
  +── XDP_PASS:     continue to normal networking stack (most packets)
  |
  +── XDP_ABORTED:  drop + increment error counter (bug in program)

Performance:
  XDP_DROP: ~100ns/packet (vs ~500ns for iptables DROP in PREROUTING)
  XDP_REDIRECT to AF_XDP socket: near-zero-copy to userspace
```

```bash
# Load an XDP program (requires libbpf/bpftool)
docker exec kind-control-plane bash -c \
  'ip link show eth0 | grep xdp || echo "no XDP program attached"'

# Cilium uses XDP for high-performance services
kubectl -n kube-system exec -it cilium-agent -- \
  cilium bpf lb list 2>/dev/null | head -20
```

---

## Debugging

### Scenario 1: Intermittent connection failures to a Kubernetes Service

```bash
# Step 1: Check if conntrack table is full
docker exec kind-control-plane \
  sysctl net.netfilter.nf_conntrack_count net.netfilter.nf_conntrack_max

# Step 2: Check for conntrack drops
docker exec kind-control-plane \
  conntrack -S 2>/dev/null

# Step 3: Check for iptables rule traversal issues
docker exec kind-control-plane \
  iptables -t nat -L KUBE-SERVICES -n -v | sort -k1 -rn | head -10
# High packet counts on KUBE-MARK-DROP indicate routing failures

# Step 4: Trace packet path with iptables logging (temporary)
docker exec kind-control-plane bash -c \
  'iptables -t nat -I PREROUTING -d 10.96.0.1 -j LOG --log-prefix "PREROUTING: "
   dmesg | tail -20
   iptables -t nat -D PREROUTING -d 10.96.0.1 -j LOG --log-prefix "PREROUTING: "'
```

### Scenario 2: Pod can't reach external internet but can reach other pods

```bash
# Check if MASQUERADE rule exists for pod CIDR
docker exec kind-control-plane \
  iptables -t nat -L POSTROUTING -n -v | grep -E 'MASQUERADE|KUBE-POST'

# Check if ip_forward is enabled
docker exec kind-control-plane \
  sysctl net.ipv4.ip_forward
# Should be 1; if 0, all forwarding is broken

# Verify route for external traffic
docker exec kind-control-plane \
  ip route show table main
```

### Scenario 3: High kernel CPU usage on a node under network load

```bash
# Check softirq distribution across CPUs
docker exec kind-control-plane \
  mpstat -P ALL 1 3 | grep -v '%idle' | head -20

# Check if interrupts are balanced across cores
docker exec kind-control-plane \
  cat /proc/interrupts | grep eth | awk '{sum=0; for(i=2;i<=NF-5;i++) sum+=$i; print $NF, sum}'

# Enable irqbalance or set CPU affinity manually
docker exec kind-control-plane \
  grep 'irqbalance' /proc/*/comm 2>/dev/null
```

### Scenario 4: Diagnose packet drops at specific netfilter hook

```bash
# nftables tracing (modern equivalent of iptables LOG)
docker exec kind-control-plane bash -c \
  'nft add table ip debug
   nft add chain ip debug trace { type filter hook prerouting priority -300\; }
   nft add rule ip debug trace meta nftrace set 1
   nft monitor trace &
   sleep 5
   kill %1
   nft delete table ip debug'
```

---

## Checkpoint

**Q1: A pod sends a request to ClusterIP 10.96.0.1:80. Walk through every kernel subsystem the packet traverses from the pod's send() to the destination pod's recv().**

A: (1) Pod calls `send()` → `tcp_sendmsg()` → `ip_output()`. (2) `NF_INET_LOCAL_OUT` OUTPUT chain: iptables checks KUBE-SERVICES, matches ClusterIP, DNAT rewrites dst to PodIP:TargetPort. conntrack creates an entry. (3) `NF_INET_POST_ROUTING` POSTROUTING. (4) Routing: dst is on local pod CIDR, route via cbr0 bridge. (5) ARP/neighbor lookup for PodIP MAC. (6) Packet transmitted on veth pair into destination pod's namespace. (7) Destination pod's NIC receives, `ip_rcv()`, `NF_INET_PRE_ROUTING` INPUT (conntrack marks as REPLY, reverse SNAT restores src to ClusterIP for the recipient). (8) `tcp_v4_rcv()` → socket buffer → `recv()` unblocks.

**Q2: Why does kube-proxy's iptables mode fail under high connection rates from a single pod to a single Service, while IPVS does not?**

A: iptables rules are evaluated sequentially per packet. For a Service with N endpoints, each new connection traverses up to N KUBE-SEP rules. At O(N) rules per packet and high connection rate, the CPU cycles in `iptables_do_table` become measurable. Additionally, all iptables operations hold `xt_lock`, serializing across CPUs. IPVS (IP Virtual Server) uses a hash table: O(1) lookup per connection regardless of endpoint count, and uses per-CPU data structures avoiding the global lock. For >1000 Services or >10K endpoints, IPVS is required for production use.

**Q3: Explain the conntrack asymmetry bug that occurs when a pod talks to itself via ClusterIP and how it manifests.**

A: "Hairpin" or "loopback" mode: pod A sends to ClusterIP, DNAT sends it back to pod A's own PodIP. conntrack sees the ORIGINAL 5-tuple (pod-A-IP:src → ClusterIP:80) and creates an entry. The DNAT'd packet arrives at pod A as (pod-A-IP:src → pod-A-IP:80), processed as a new incoming connection. The reply (pod-A-IP:80 → pod-A-IP:src) is not matched by the conntrack ORIGINAL tuple (which had ClusterIP as dst), so it gets SNAT'd incorrectly or dropped. kube-proxy handles this with `KUBE-MARK-MASQ` + MASQUERADE for hairpin traffic, forcing SNAT so the reply has an external src address that conntrack can match. Without `hairpin-mode=promiscuous-bridge` (or equivalent), self-ClusterIP traffic fails silently.

**Q4: A packet arrives at a Kubernetes node for a Service ClusterIP. The iptables PREROUTING rule rewrites dst to PodIP. Describe what conntrack does on the reply path.**

A: conntrack stores the DNAT translation in the connection's tuple pair. When the reply arrives (src=PodIP, dst=client-pod-IP), conntrack matches it via the REPLY tuple (which is the inverse of the DNAT'd ORIGINAL). The `nf_nat_manip_pkt()` function in the PREROUTING hook restores the ORIGINAL src address (ClusterIP) in the reply packet before it reaches the client pod. This ensures the client sees replies appearing to come from the ClusterIP, not the PodIP — critical for connection semantics and health check logic.

**Q5: What is the difference between `nf_conntrack_tcp_timeout_established` (default 432000s = 5 days) and the TCP keepalive timer, and why does each matter for Kubernetes?**

A: These operate independently. TCP keepalive is an application/socket-layer mechanism: if `SO_KEEPALIVE` is set, the kernel sends empty ACK probes after `tcp_keepalive_time` (default 7200s = 2h) of inactivity; if no response after retries, the connection is reset. Conntrack timeout is the kernel's conntrack entry expiry: if no packet matches the 5-tuple for 5 days, the entry is deleted. For Kubernetes: a gRPC connection that is idle but alive (health checks every 30s) keeps conntrack entries valid indefinitely. The 5-day default means conntrack table fills with dormant entries from dead pods/nodes if no RST was sent. Setting `nf_conntrack_tcp_timeout_established` to 1800s and relying on application keepalives is a common tuning for high-connection-rate clusters.
