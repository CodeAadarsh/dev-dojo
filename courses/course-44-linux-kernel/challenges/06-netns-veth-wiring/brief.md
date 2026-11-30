# Challenge 06 — Netns Veth Wiring

## Incident Report

**Time:** 09:45 UTC  
**Severity:** P2 — New CNI plugin failing to bring up pod networking  
**Root cause:** Engineer didn't understand veth pair lifecycle, left interfaces in the wrong namespace

A team was writing a custom CNI plugin for a bare-metal cluster. Pods were being created but had no network connectivity. `kubectl exec` into pods showed only a loopback interface. The CNI binary was running but silently failing after creating the veth pair because it was assigning the IP to the wrong end before moving it into the pod's network namespace. The assignment failed silently, left the IP on a detached interface in the host namespace, and the pod started with no routes.

Understanding veth pairs and network namespaces from first principles is not optional knowledge for anyone running Kubernetes.

---

## Background: Network Namespaces

A network namespace is an isolated instance of the network stack. Each namespace has its own:

- Network interfaces (including loopback)
- Routing tables
- iptables/nftables rules
- Socket table
- `/proc/net/*` entries

When a container or pod starts, the runtime creates a new network namespace. The pod's processes live in this namespace and see only the interfaces assigned to it. By default a fresh namespace has only `lo` (loopback) and nothing else.

```bash
# Create a network namespace
ip netns add my-ns

# List namespaces
ip netns list

# Run a command inside a namespace
ip netns exec my-ns ip link show

# Delete a namespace
ip netns del my-ns
```

Network namespaces are stored as bind mounts under `/var/run/netns/`. Named namespaces (created with `ip netns add`) persist until deleted. The kernel also creates anonymous namespaces for each process (accessible via `/proc/<pid>/ns/net`).

---

## Background: veth Pairs

A virtual ethernet (veth) pair is a pair of virtual network interfaces that are linked together at the kernel level. Anything sent into one end comes out the other end. Think of it as a virtual crossover cable connecting two network namespaces.

```
Namespace A                     Namespace B
  [veth-alpha] <===============> [veth-beta]
  10.44.1.1/24                   10.44.1.2/24
```

Packets sent from `veth-alpha` in namespace A emerge from `veth-beta` in namespace B, and vice versa. The kernel handles this through the `drivers/net/veth.c` driver — `veth_xmit()` calls `dev_forward_skb()` to deliver the skb directly to the peer device.

### Creating a veth pair

```bash
# Creates veth-alpha and veth-beta as a linked pair, both in the current namespace
ip link add veth-alpha type veth peer name veth-beta
```

After this command, both interfaces exist in the current (host) namespace. You can verify:

```bash
ip link show type veth
# 5: veth-beta@veth-alpha: <BROADCAST,MULTICAST> mtu 1500 ...
# 6: veth-alpha@veth-beta: <BROADCAST,MULTICAST> mtu 1500 ...
```

The `@` notation shows the peer: `veth-alpha@veth-beta` means "veth-alpha, whose peer is veth-beta".

### Moving a veth end into a namespace

```bash
ip link set veth-alpha netns dojo-ns-alpha
ip link set veth-beta netns dojo-ns-beta
```

After this, `veth-alpha` is only visible from inside `dojo-ns-alpha`, and `veth-beta` only from `dojo-ns-beta`. They are no longer visible from the host namespace (`ip link show` won't list them).

---

## The Full Wiring Sequence

```bash
# 1. Create the pair
ip link add veth-alpha type veth peer name veth-beta

# 2. Move each end into its namespace
ip link set veth-alpha netns dojo-ns-alpha
ip link set veth-beta netns dojo-ns-beta

# 3. Assign IPs
ip netns exec dojo-ns-alpha ip addr add 10.44.1.1/24 dev veth-alpha
ip netns exec dojo-ns-beta  ip addr add 10.44.1.2/24 dev veth-beta

# 4. Bring interfaces up
ip netns exec dojo-ns-alpha ip link set veth-alpha up
ip netns exec dojo-ns-beta  ip link set veth-beta up

# 5. Also bring loopback up (needed in some cases)
ip netns exec dojo-ns-alpha ip link set lo up
ip netns exec dojo-ns-beta  ip link set lo up

# 6. Verify
ip netns exec dojo-ns-alpha ping -c 2 10.44.1.2
```

The kernel automatically installs a connected route (`10.44.1.0/24 dev veth-alpha`) in each namespace when you add the IP address. No explicit `ip route add` needed for same-subnet communication.

---

## What CNI Plugins Actually Do

Every CNI plugin (Flannel, Calico, Cilium, Weave) performs a variation of the veth wiring sequence above. The difference is in what they put on the host side:

### Flannel (VXLAN mode)
```
Pod namespace          Host namespace         VXLAN tunnel
  [eth0] <--> [vethXXXX] <--> [cni0 bridge] <--> [flannel.1] <--> other nodes
```

Flannel creates a Linux bridge `cni0` and attaches each pod's veth to it. Inter-node traffic goes through a VXLAN overlay on `flannel.1`.

### Calico (BGP mode)
```
Pod namespace          Host namespace
  [eth0] <--> [cali1234] --route--> [host routing table] --BGP--> other nodes
```

Calico doesn't use a bridge. It configures the host routing table so traffic to each pod's IP is routed via the veth. Routes are distributed via BGP (using Bird or its own BGP implementation).

### Cilium (eBPF mode)
```
Pod namespace          Host namespace
  [eth0] <--> [lxcXXXX] --eBPF--> [eBPF maps/programs] --> other nodes
```

Cilium attaches eBPF programs directly to the veth interfaces using TC (traffic control) hooks. The eBPF programs handle routing, load balancing (kube-proxy replacement), and network policy enforcement entirely in the kernel — no iptables required.

---

## Inspecting Namespaces

```bash
# List all named namespaces
ip netns list

# Show interfaces in a namespace
ip netns exec dojo-ns-alpha ip link show

# Show addresses in a namespace
ip netns exec dojo-ns-alpha ip addr show

# Show routing table in a namespace
ip netns exec dojo-ns-alpha ip route show

# See which network namespace a process is in
ls -la /proc/<pid>/ns/net
```

---

## Common Mistakes

**Assigning IP before moving into namespace:**  
If you do `ip addr add 10.44.1.1/24 dev veth-alpha` while `veth-alpha` is still in the host namespace, the address goes to the wrong namespace. When you later move `veth-alpha` to `dojo-ns-alpha`, the address does *not* travel with it (address is associated with the interface in the current namespace's routing table, but the interface move resets its configuration). Always move first, then configure.

**Forgetting to bring interfaces up:**  
A veth interface is DOWN by default. `ping` will fail silently with "Network unreachable" or "Destination Host Unreachable" if the interface is down. Always run `ip link set <iface> up` after assigning the address.

**IP addresses on different subnets:**  
If `veth-alpha` has `10.44.1.1/24` and `veth-beta` has `10.44.2.1/24`, there is no direct route between them. For cross-subnet routing you'd need an explicit route or a router. Keep both on the same `/24` for this challenge.

---

## Verifying Your Work

```bash
# Check the veth in alpha
ip netns exec dojo-ns-alpha ip link show

# Check the IP is assigned
ip netns exec dojo-ns-alpha ip addr show

# Check the auto-installed route
ip netns exec dojo-ns-alpha ip route show

# Ping
ip netns exec dojo-ns-alpha ping -c 2 10.44.1.2
```

Then run `verify.sh` from the host to receive the flag.
