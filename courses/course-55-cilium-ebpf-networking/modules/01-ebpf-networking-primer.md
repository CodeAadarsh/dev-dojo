# eBPF Networking Primer: BPF Maps, XDP, TC Hooks, and the Verifier

> **Module 01 · Course 55** — Everything Cilium does is an eBPF program. Before you can reason about Cilium's datapath, you need to understand the substrate: what BPF maps are, where programs attach in the network stack, how the verifier decides if a program is safe, and how JIT turns BPF bytecode into native machine code at load time.

---

## Why eBPF Changed Networking

The kernel network stack was designed in 1991. For decades, every packet touched at minimum: the NIC driver, `netif_receive_skb`, the routing subsystem, `netfilter` (iptables), `conntrack`, and finally the socket layer. That's 15,000+ lines of non-negotiable C for every packet, regardless of whether you need it.

eBPF breaks this assumption. You can attach a small verified program at the first point a packet enters the kernel — before `netif_receive_skb` — and either drop it, redirect it, or modify it. Zero iptables. Zero conntrack. For a 100k-pod cluster doing 10M pps, this matters.

---

## BPF Maps: The Data Structure Layer

BPF maps are kernel-resident key-value stores that persist across program invocations and can be accessed from both BPF programs and userspace. They are the memory model of eBPF — programs don't have global variables in the traditional sense; they share state through maps.

### Map Types Relevant to Networking

**BPF_MAP_TYPE_HASH**

A hash table in the kernel. O(1) average lookup. Used by Cilium to store:
- Policy decisions keyed by (source IP, dest IP, port, proto)
- Endpoint identity mappings (security label → numeric identity)
- NAT tables (pre-NAT tuple → post-NAT tuple)

```c
struct {
    __uint(type, BPF_MAP_TYPE_HASH);
    __uint(max_entries, 65536);
    __type(key,   struct policy_key);   // 20 bytes
    __type(value, struct policy_entry); // 8 bytes
} POLICY_MAP SEC(".maps");
```

**BPF_MAP_TYPE_ARRAY**

Fixed-size, O(1), zero allocation. Keys are u32 indices 0..N-1. Values are pre-allocated at map creation. Cilium uses arrays for per-CPU statistics counters (packet counts, byte counts) and for config flags that need lock-free reads.

**BPF_MAP_TYPE_LRU_HASH**

Like HASH but the kernel automatically evicts the least recently used entry when full. Critical for connection tracking and NAT tables — you can't pre-size conntrack because connection counts are unbounded. LRU gives bounded memory with graceful degradation under load. Cilium uses `BPF_MAP_TYPE_LRU_PERCPU_HASH` for per-CPU LRU to avoid lock contention.

**BPF_MAP_TYPE_PERCPU_HASH / PERCPU_ARRAY**

Maintains separate value slots per CPU. Reads are CPU-local (no cache ping-pong). Writes never contend. Stats counters are the canonical use case. The tradeoff: you must aggregate across CPUs in userspace.

**BPF_MAP_TYPE_PROG_ARRAY**

An array whose values are BPF program file descriptors. Enables *tail calls*: a BPF program calls `bpf_tail_call()` into another program. Because the BPF stack is 512 bytes and programs are limited to 1M instructions (pre-5.2: 4096), tail calls let Cilium split the datapath logic into composable units — L3 processing, L4 policy, L7 proxy redirection — chained via prog_array.

**BPF_MAP_TYPE_SOCKMAP / SOCKHASH**

Maps of sockets. Used by Cilium's socket-level load balancing: when a process calls `connect()` to a ClusterIP, the BPF program rewrites the destination to a backend socket *before the packet ever hits the network*. This is why `kubectl exec` into a Cilium pod can reach a Service without an iptables DNAT rule.

### Map Sharing and Pinning

Maps live at paths under `/sys/fs/bpf/`. Cilium pins its maps at `/sys/fs/bpf/tc/globals/`:

```
/sys/fs/bpf/tc/globals/
  cilium_calls_00000     # prog_array for tail calls
  cilium_ct4_global      # LRU hash: global conntrack (IPv4)
  cilium_lb4_services_v2 # LB service definitions
  cilium_lb4_backends_v3 # LB backend pool
  cilium_policy_00000    # hash: per-endpoint policy
  cilium_ipcache         # hash: IP → security identity
```

Multiple processes — cilium-agent and BPF programs — read these maps simultaneously. No locking needed: map operations are atomic at the entry level.

---

## Attachment Points: XDP vs TC

Where a BPF program runs determines what it can and cannot see.

### XDP — eXpress Data Path

```
NIC driver                     kernel
   │
   ▼
[DMA ring buffer]
   │
   ▼
 XDP HOOK  ◄── your BPF program runs HERE
   │            (before sk_buff allocation)
   ▼
netif_receive_skb
   │
   ▼
 IP stack / tc hook ...
```

XDP programs run *before* the kernel allocates an `sk_buff` for the packet. The program receives a raw `xdp_md` context pointing directly into DMA memory. This makes XDP the fastest possible programmable hook:

- Hardware offload (XDP_OFFLOAD): runs in NIC firmware, 100 Mpps
- Native XDP: runs in driver interrupt context, 20–50 Mpps
- Generic XDP (xdpgeneric): runs after sk_buff allocation, 2–5 Mpps

XDP return codes:

| Code | Action |
|------|--------|
| `XDP_PASS` | Continue to normal kernel stack |
| `XDP_DROP` | Drop immediately (no sk_buff, no netstat++) |
| `XDP_TX` | Transmit back out the same NIC |
| `XDP_REDIRECT` | Forward to another NIC, CPU, or socket |
| `XDP_ABORTED` | Drop + increment error counter |

Cilium uses XDP for:
- DDoS packet dropping (rate limiting at wire speed)
- Accelerated load-balancing: redirect packets to backend pods without full IP stack traversal
- Node port handling in `kubeProxyReplacement=true` mode

### TC — Traffic Control Hook

```
sk_buff allocated
   │
   ▼
 XDP (if attached)
   │
   ▼
netif_receive_skb
   │
   ▼
IP routing decision
   │
   ▼
 TC INGRESS hook ◄── BPF program here (ingress classifier)
   │
   ▼
 (local delivery or forward)
   │
   ▼
 TC EGRESS hook  ◄── BPF program here (egress classifier)
   │
   ▼
 NIC transmit
```

TC programs receive full `sk_buff` context including all protocol headers. Compared to XDP:
- Slower (sk_buff allocated) but can see L4–L7 headers directly
- Can attach to both physical and virtual interfaces (veth, loopback)
- Can modify packet headers and metadata
- Bidirectional: separate programs on ingress and egress

Cilium attaches TC programs to every pod's veth pair. The ingress TC program on the host-side veth is where Cilium applies network policy for *incoming* traffic to the pod. The egress TC program is where it applies policy for *outgoing* traffic.

Return codes for TC BPF:

| Code | Action |
|------|--------|
| `TC_ACT_OK` (0) | Accept, continue processing |
| `TC_ACT_SHOT` (2) | Drop |
| `TC_ACT_REDIRECT` (7) | Forward to another interface |
| `TC_ACT_STOLEN` (4) | Packet consumed (e.g., passed to proxy) |

---

## The BPF Verifier

The kernel will not load an arbitrary BPF program. Before JIT compilation, the program passes through the **verifier** — a static analysis engine that proves the program is safe to run in kernel context.

What the verifier checks:

**1. Termination** — Every possible execution path must reach `BPF_EXIT_INSN`. Backward jumps (loops) are only allowed in kernels ≥ 5.3 with bounded loop verification. The verifier simulates every branch and confirms no infinite loop is possible.

**2. Memory safety** — Every pointer dereference must be bounds-checked before use. If your program does:

```c
void *data = (void *)(long)ctx->data;
void *data_end = (void *)(long)ctx->data_end;
struct ethhdr *eth = data;
// MUST check before dereferencing:
if (data + sizeof(*eth) > data_end) return XDP_DROP;
// Now safe to read eth->h_proto
```

Skipping the bounds check causes the verifier to reject with `invalid access to packet`.

**3. Register tracking** — The verifier tracks the type and value range of every register across every execution path. It knows whether a register contains a valid pointer, a scalar, or an unknown value. This state is the core of verified safety.

**4. Helper function call safety** — BPF programs cannot call arbitrary kernel functions. They call `bpf_helper_*` functions. Each helper has a prototype that the verifier checks against the caller's argument types.

**5. Stack depth** — Total BPF stack ≤ 512 bytes. Tail calls do not add to the stack depth (they replace the current frame). The verifier rejects programs that overflow.

Verifier error messages are notoriously cryptic. Common ones:

```
# Pointer arithmetic on ctx->data without bounds check
invalid access to packet, off=14 size=4, R2(id=1,off=14,r=14)

# Null pointer dereference: map lookup returns NULL; you didn't check
R0 invalid mem access 'map_value_or_null'

# Loop detected (pre-5.3 kernel)
back-edge from insn X to Y
```

### Verifier Complexity Limits

The verifier limits explored states to avoid combinatorial explosion. Pre-5.2 kernels: 4096 instructions. Post-5.2: 1 million instructions, 10,000 states. Even with 1M instructions, deeply nested conditionals can hit the state limit. The standard solution is tail calls: split the program and use `bpf_tail_call()` to chain them.

---

## JIT Compilation

Once the verifier accepts a program, the kernel JIT-compiles BPF bytecode to native machine code. On x86-64, the BPF ABI (registers, calling convention) maps directly to x86-64 registers:

```
BPF r0  → rax  (return value)
BPF r1  → rdi  (arg 1 / ctx pointer)
BPF r2  → rsi  (arg 2)
BPF r3  → rdx  (arg 3)
BPF r4  → rcx  (arg 4)
BPF r5  → r8   (arg 5)
BPF r6  → rbx  (callee-saved)
BPF r7  → r13  (callee-saved)
BPF r8  → r14  (callee-saved)
BPF r9  → r15  (callee-saved)
BPF r10 → rbp  (frame pointer, read-only)
```

A single BPF instruction compiles to 1–3 native instructions. A `bpf_map_lookup_elem()` call becomes a direct call into a kernel function pointer — no context switch, no vDSO, pure kernel execution.

JIT is enabled by default on modern kernels:

```bash
cat /proc/sys/net/core/bpf_jit_enable   # 1 = enabled
cat /proc/sys/net/core/bpf_jit_harden   # 0 = off, 1 = unpriv, 2 = all
```

`bpf_jit_harden=2` randomizes immediate values and function pointers in JIT output — mitigates Spectre/Meltdown for untrusted BPF programs.

---

## Map Sharing Between Programs: The Cilium Pattern

Cilium runs dozens of BPF programs simultaneously across potentially thousands of veth interfaces. All of them share a small set of pinned maps at `/sys/fs/bpf/tc/globals/`. This is architecturally significant:

```
pod-A veth TC egress program
        │
        ▼ lookup
  cilium_policy_00000  (pinned hash map)
        ▲
        │ lookup
pod-B veth TC ingress program

        cilium-agent daemon
        │
        ▼ write
  cilium_policy_00000
```

When you apply a `CiliumNetworkPolicy`, cilium-agent computes the policy, translates it to BPF map entries, and writes them to the pinned maps. All running BPF programs pick up the change immediately — no reload, no restart. This is the mechanism behind Cilium's claim of "zero-downtime policy updates."

---

## Inspecting Live BPF State

```bash
# List all BPF programs on the node
bpftool prog list

# Dump a specific program's JIT-compiled instructions
bpftool prog dump jited id 42

# List all pinned maps
bpftool map list

# Dump the ipcache map (IP → identity)
bpftool map dump pinned /sys/fs/bpf/tc/globals/cilium_ipcache

# Show all BPF programs attached to an interface
tc filter show dev eth0 ingress
tc filter show dev eth0 egress

# Check XDP program on a NIC
ip link show dev eth0  # XDP line appears if attached
```

The `cilium` CLI wraps many of these:

```bash
cilium bpf endpoint list    # endpoints and their BPF prog IDs
cilium bpf policy get       # policy map for an endpoint
cilium bpf nat list         # NAT table entries
cilium bpf lb list          # load balancer service/backend tables
```

---

## Key Takeaways

- BPF maps are the shared memory between kernel BPF programs and userspace. Cilium's entire datapath state lives in pinned maps.
- XDP runs before `sk_buff` allocation — it's the fastest drop/redirect path. TC runs after and has access to full packet metadata on both physical and virtual interfaces.
- The verifier is not optional and not bypassable. Every program must prove termination, memory safety, and type correctness before it runs in the kernel.
- JIT turns BPF bytecode into native code with ~1:2 instruction expansion. There is no interpreter penalty in production.
- Policy updates in Cilium are atomic map writes — BPF programs see new policy without being reloaded.

## Debugging eBPF Programs

Understanding verifier errors and BPF map state is the first skill needed when Cilium's datapath misbehaves.

| Symptom | Likely cause | Fix |
|---------|-------------|-----|
| `invalid access to packet, off=N size=M` in verifier output | BPF program dereferences packet data without checking bounds against `data_end` | Add `if (data + offset > data_end) return XDP_DROP;` before every dereference |
| `R0 invalid mem access 'map_value_or_null'` from verifier | Map lookup result used without a NULL check | Check `if (!val) return ...;` immediately after every `bpf_map_lookup_elem` call |
| `back-edge from insn X to Y` on kernel < 5.3 | Loop in BPF program not supported before bounded loop verification | Unroll the loop or rewrite as tail calls via `BPF_MAP_TYPE_PROG_ARRAY` |
| `bpf_jit_enable` is 0; programs run slowly | JIT compilation is disabled; BPF is running interpreted | Set `sysctl net.core.bpf_jit_enable=1` and reload the program |
| `bpftool map dump` shows stale entries that never expire | Using `BPF_MAP_TYPE_HASH` instead of `LRU_HASH` for a conntrack-style map | Switch to `BPF_MAP_TYPE_LRU_PERCPU_HASH` for automatic LRU eviction |
| XDP program drops all traffic including legitimate flows | Incorrect return code; returning `XDP_DROP` on the fall-through path | Add an explicit `return XDP_PASS;` as the final statement for unmatched packets |
| TC program attached to wrong hook direction | Egress policy applied on ingress hook; traffic allowed when it should be dropped | Verify with `tc filter show dev <iface> ingress` and `... egress` that programs are on the intended hook |

### Diagnose each

```bash
# List all BPF programs and their attachment points
bpftool prog list

# Find which program is attached to a specific interface
tc filter show dev eth0 ingress
tc filter show dev eth0 egress

# Dump the ipcache map to verify IP-to-identity mappings
bpftool map dump pinned /sys/fs/bpf/tc/globals/cilium_ipcache | head -40

# Check if JIT is enabled and what hardening level is set
sysctl net.core.bpf_jit_enable net.core.bpf_jit_harden

# View the JIT-compiled output of a specific BPF program
bpftool prog dump jited id <prog-id>
```

## Checkpoint

You're ready for the next module when you can, without looking anything up:

1. Explain why XDP is faster than TC-level processing and name the three XDP modes in order of packet throughput.
2. Describe what a BPF map is, explain the difference between `BPF_MAP_TYPE_HASH` and `BPF_MAP_TYPE_LRU_HASH`, and give the reason Cilium uses LRU for connection tracking.
3. Explain what the BPF verifier checks, and describe why the bounds check pattern `if (data + sizeof(*eth) > data_end)` is mandatory.
4. Walk through what the verifier error `R0 invalid mem access 'map_value_or_null'` means and write the two-line fix.
5. Explain what `BPF_MAP_TYPE_PROG_ARRAY` enables and why tail calls are used to work around the 512-byte stack limit.
6. Explain what BPF map pinning at `/sys/fs/bpf/tc/globals/` means and why it allows policy updates without reloading programs.
7. Describe the register mapping from BPF r0–r10 to x86-64 registers and explain why JIT makes BPF programs run at near-native speed.
8. Explain why `BPF_MAP_TYPE_PERCPU_HASH` is used for statistics counters and describe the userspace aggregation step it requires.

➡ Next: Module 2 — Cilium Architecture
