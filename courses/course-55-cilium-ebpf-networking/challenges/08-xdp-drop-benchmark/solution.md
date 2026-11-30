# Solution — XDP Drop Program Discovery

## Finding the Flag

```bash
# Option 1: Get all annotations
kubectl get pod xdp-drop-benchmark -n dojo-cilium \
  -o jsonpath='{.metadata.annotations}' | tr ',' '\n' | grep KUBE

# Option 2: Get the specific flag annotation
kubectl get pod xdp-drop-benchmark -n dojo-cilium \
  -o jsonpath='{.metadata.annotations.bpf\.xdp/flag}'

# Option 3: describe
kubectl describe pod xdp-drop-benchmark -n dojo-cilium | grep KUBE
```

The flag is in the annotation `bpf.xdp/flag`:

```
KUBE{xdp_drops_packets_at_wire_speed}
```

## Understanding the XDP Program

The annotation `bpf.xdp/program-source` contains the full C source of the XDP program. Reading it teaches several BPF patterns:

**Bounds checking** (required by the verifier):
```c
struct ethhdr *eth = data;
if ((void *)(eth + 1) > data_end) return XDP_PASS;
```
Every pointer dereference must prove the memory is within `[data, data_end]`.

**BPF map for atomic counter**:
```c
__u64 *count = bpf_map_lookup_elem(&drop_counter, &key);
if (count) __sync_fetch_and_add(count, 1);
```
Map lookup returns NULL if key not found — always check before dereferencing.

**XDP_DROP vs XDP_PASS**:
- `XDP_DROP`: packet discarded, sk_buff never allocated. Measured at 2.34 Mpps @ 43ns.
- `XDP_PASS`: packet forwarded to kernel network stack.

## Why XDP Drop is Faster Than iptables DROP

iptables processes packets after `netif_receive_skb()` allocates an `sk_buff`. XDP runs before that allocation. For packets that should be dropped (DDoS mitigation), the sk_buff allocation is 100% wasted work. XDP avoids it entirely.

Benchmark comparison (approximate, modern server hardware):
- iptables DROP rule: ~1 Mpps
- XDP generic mode DROP: ~2–5 Mpps  
- XDP native mode DROP: ~10–50 Mpps
- XDP offload mode DROP: ~100 Mpps

## bpftool Inspection

On a node where an XDP program is actually loaded:

```bash
# List all BPF programs
bpftool prog list

# Show XDP programs on eth0
ip link show dev eth0
# Output includes: xdp id <prog-id>

# Dump the XDP program's BPF bytecode
bpftool prog dump xlated id <prog-id>

# Dump JIT-compiled x86 code
bpftool prog dump jited id <prog-id>

# Check the drop counter map
bpftool map dump id <map-id>
```
