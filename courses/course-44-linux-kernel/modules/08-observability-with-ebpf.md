# Module 8: Observability with eBPF

In 2020, Netflix's performance team published findings on their production Linux hosts showing that ~60% of observed latency spikes were invisible to both APM agents and traditional `perf`/`strace` tooling because they occurred inside the kernel — specifically in scheduler wakeup latency, page fault handling, and TCP retransmit logic. eBPF closed that gap. Falco now detects container escapes in real time using eBPF tracepoints. Cilium replaced 100K+ iptables rules with eBPF maps at scale. This module builds the mental model for all three.

---

## eBPF Architecture

eBPF programs run in the kernel but are verified before execution. The userspace program loads them; the kernel verifies, JIT-compiles, and attaches them to events.

```text
┌─────────────────────────────────────────────────────────────────┐
│                        KERNEL SPACE                              │
│                                                                  │
│  Tracepoints / kprobes / XDP / TC hooks / sock_ops / ...        │
│         │                                                        │
│         │ event fires                                            │
│         v                                                        │
│  ┌─────────────┐    ┌──────────────┐    ┌────────────────────┐  │
│  │  eBPF       │    │  BPF Verifier│    │  JIT Compiler      │  │
│  │  Bytecode   │───►│  (DAG check, │───►│  (x86_64/arm64)    │  │
│  │  (ELF .o)   │    │  type safety,│    │  runs in kernel at  │  │
│  └─────────────┘    │  bounds check│    │  event fire time)   │  │
│                     └──────────────┘    └────────────────────┘  │
│                                                │                 │
│  ┌────────────────────────────────────────┐   │                 │
│  │  BPF Maps (shared memory)              │◄──┘                 │
│  │  - Array maps (indexed by int)         │                     │
│  │  - Hash maps (arbitrary key)           │                     │
│  │  - Ring buffers (perf_event output)    │                     │
│  │  - LRU hash, per-CPU maps, etc.        │                     │
│  └────────────────────────────────────────┘                     │
│                        │                                        │
└────────────────────────│────────────────────────────────────────┘
                         │  mmap / bpf() syscall
┌────────────────────────│────────────────────────────────────────┐
│                        v                                        │
│  USERSPACE PROGRAM (Python/Go/C + libbpf / BCC)                 │
│  - Calls bpf(BPF_PROG_LOAD) to load+verify program              │
│  - Calls bpf(BPF_MAP_CREATE) to create maps                     │
│  - Reads maps to aggregate/display data                          │
│  - bpftrace: wraps all this in a scripting language              │
└─────────────────────────────────────────────────────────────────┘
```

The key insight: eBPF programs are **not** kernel modules. They run in a sandbox enforced by the verifier. A bug in an eBPF program cannot crash the kernel (the verifier rejects programs that could do so). This is what makes them safe to run in production.

---

## BPF Verifier: What It Actually Checks

```text
Verification happens at load time (bpf() syscall with BPF_PROG_LOAD).

1. DAG check (no unbounded loops):
   The CFG (control flow graph) must be a DAG.
   Bounded loops (since Linux 5.3) allowed if trip count provable.
   bpftrace's interval/for-loop maps to bounded iteration.

2. Register state tracking:
   Verifier tracks the type and range of every register at every instruction.
   r0-r9: general purpose; r10: frame pointer (read-only).
   Before dereferencing a pointer: verifier checks for NULL (must have checked).
   Before array access: verifier checks index bounds.
   Example: map lookup returns a nullable pointer; must check != NULL before use.

3. Memory access bounds:
   Stack: limited to 512 bytes.
   Map values: access bounds checked against map value size.
   Packet data: must use pkt_data + offset < pkt_end pattern
     (the verifier understands this idiom and allows bounded packet access).

4. Helper function allow-list:
   eBPF programs can only call kernel functions via bpf_* helpers.
   e.g., bpf_map_lookup_elem(), bpf_perf_event_output(), bpf_get_current_pid_tgid()
   Cannot call arbitrary kernel functions (addressed by kfuncs in newer kernels).

5. Program size limit:
   Linux 5.2+: 1 million instructions (effectively unlimited for real use).
   Pre-5.2: 4096 instructions.
```

---

## Attach Point Taxonomy

```text
Probe type        Stability  Where attached                Use case
─────────────────────────────────────────────────────────────────────
tracepoint        STABLE     Kernel tracepoint sites       Syscall entry/exit,
                             sys_enter_*, sched_switch,    scheduler, block I/O
                             block_rq_complete, etc.       Safe for production

kprobe            UNSTABLE   Any kernel function entry     Deep kernel inspection
                             kernel: function name         Breaks on kernel update
                             e.g., do_sys_open, tcp_sendmsg

kretprobe         UNSTABLE   Any kernel function return    Return value capture
                             e.g., tcp_v4_connect return   (error codes, latency)

uprobe            PROCESS    User-space function entry     App-level tracing
                             e.g., libc:malloc             without code changes
                             Go runtime goroutine entry

uretprobe         PROCESS    User-space function return    Return value, latency
                             perf attach by binary+offset

XDP               NIC-dep    Network driver receive        Ultra-high-speed
                             before sk_buff allocation     packet processing

TC (tc_cls)       STABLE     Traffic control ingress/      Per-packet policy,
                             egress hooks                  Cilium service routing

sock_ops          STABLE     TCP state machine events      Connection lifetime,
                             BPF_SOCK_OPS_TCP_CONNECT_CB   RTT measurement

socket filter     STABLE     Raw socket packet filter      tcpdump BPF backend

LSM               STABLE     Linux Security Module hooks   Security policy (Falco)
                             inode_permission, etc.
```

```bash
# List all available tracepoints
docker run --rm --privileged ubuntu:24.04 \
  ls /sys/kernel/debug/tracing/events/ | head -20

# List syscall tracepoints
docker run --rm --privileged ubuntu:24.04 \
  ls /sys/kernel/debug/tracing/events/syscalls/ | grep enter | head -10
```

---

## CO-RE: Compile Once, Run Everywhere

eBPF programs access kernel struct fields by offset. Kernel versions change struct layouts; a program compiled against kernel 5.15 headers would read garbage on a 5.4 kernel.

```text
Problem:
  struct task_struct {           struct task_struct {
    ...                            ...
    pid_t pid;      ← offset 42    int __state;   ← new field added
    ...                            pid_t pid;     ← now offset 46
  };  (kernel 5.4)               };  (kernel 5.15)

CO-RE solution:
  1. BTF (BPF Type Format): kernel embeds type info in vmlinux
     $ ls -la /sys/kernel/btf/vmlinux   ← kernel self-describes its types
     bpftool btf dump file /sys/kernel/btf/vmlinux | grep task_struct

  2. libbpf relocation: when loading the eBPF program, libbpf reads the
     local BTF (from compilation) and the kernel BTF, computes the offset
     difference, and patches the eBPF bytecode's load instructions.

  3. Result: single .o file ships and loads correctly on any BTF-enabled kernel.

bpftrace uses CO-RE automatically.
BCC (older) recompiles LLVM at attach time (requires kernel headers on target).
libbpf-based tools use CO-RE (preferred for production distribution).
```

```bash
# Check if kernel has BTF (required for CO-RE)
docker run --rm --privileged ubuntu:24.04 \
  ls -la /sys/kernel/btf/vmlinux

# Dump a struct's layout via BTF
docker run --rm --privileged ubuntu:24.04 \
  bpftool btf dump file /sys/kernel/btf/vmlinux format c | grep -A 10 'struct tcp_sock {' | head -15
```

---

## bpftrace: Syntax and Primitives

bpftrace is a DTrace-inspired frontend over BPF/kprobe/tracepoint. It compiles bpftrace scripts to BPF bytecode via LLVM.

```text
Probe syntax:
  probe_type:probe_name[/filter/] { action }

probe_type:
  t / tracepoint  — kernel tracepoint
  k / kprobe      — kernel function entry
  kr / kretprobe  — kernel function return
  u / uprobe      — userspace function entry
  interval:s:N    — periodic timer (every N seconds)
  BEGIN / END     — startup / teardown

Built-in variables:
  pid, tid         — process/thread ID
  uid, gid         — user/group ID
  comm             — process name (task->comm, 16 chars)
  nsecs            — nanoseconds since boot
  cpu              — current CPU ID
  curtask          — struct task_struct * (CO-RE access)
  args             — tracepoint/uprobe argument struct

Map operations:
  @name            — global scalar (sum, max, min)
  @name[key]       — hash map indexed by key
  @name = count()  — increment by 1
  @name = sum(x)   — add x
  @name = hist(x)  — log2 histogram
  @name = lhist(x, min, max, step) — linear histogram

Aggregations (printed by bpftrace at exit or via print()):
  print(@name)     — print map contents
  clear(@name)     — clear map
  delete(@name[k]) — delete single key
```

---

## Real bpftrace One-Liners

Run these inside a privileged Ubuntu container on a kind node:

```bash
# --- Setup ---
docker run -it --rm --privileged \
  -v /sys/kernel/debug:/sys/kernel/debug \
  -v /proc:/proc \
  ubuntu:24.04 bash
apt-get install -y bpftrace
```

**Trace all openat() calls with process name and filename:**
```bash
bpftrace -e 'tracepoint:syscalls:sys_enter_openat {
  printf("%-16s %s\n", comm, str(args->filename));
}'
```
```
containerd       /var/lib/containerd/io.containerd.metadata.v1.bolt/meta.db
kubelet          /sys/fs/cgroup/kubepods/memory.current
coredns          /etc/resolv.conf
```

**Count TCP connections by process:**
```bash
bpftrace -e 'kretprobe:tcp_v4_connect /retval == 0/ {
  @[comm, pid] = count();
}
END { print(@); }'
```
```
@[kubelet, 1234]: 42
@[coredns, 5678]: 18
@[containerd, 2345]: 7
```

**Scheduler CPU time top-N over 5 seconds:**
```bash
bpftrace -e 'tracepoint:sched:sched_switch {
  @[args->next_comm] = count();
}
interval:s:5 {
  print(@);
  clear(@);
  exit();
}'
```
```
@[kubelet]: 847
@[containerd]: 312
@[kworker/0:1]: 289
@[ksoftirqd/0]: 201
@[coredns]: 94
```

**Measure page fault latency histogram (microseconds):**
```bash
bpftrace -e 'kprobe:handle_mm_fault { @start[tid] = nsecs; }
kretprobe:handle_mm_fault /@start[tid]/ {
  @us = hist((nsecs - @start[tid]) / 1000);
  delete(@start[tid]);
}'
```
```
@us:
[0]            1234 |@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@|
[1]             456 |@@@@@@@@@@@@@                        |
[2, 4)          123 |@@@                                  |
[4, 8)           45 |@                                    |
[8, 16)          12 |                                     |
[16, 32)          3 |                                     |
[32, 64)          1 |                                     |
```

**Trace block I/O latency per device:**
```bash
bpftrace -e 'tracepoint:block:block_rq_insert { @start[args->sector] = nsecs; }
tracepoint:block:block_rq_complete /@start[args->sector]/ {
  @ms[args->rwbs] = hist((nsecs - @start[args->sector]) / 1000000);
  delete(@start[args->sector]);
}'
```

**Watch inode allocation rate (file creation pressure):**
```bash
bpftrace -e 'kprobe:new_inode { @[comm] = count(); }
interval:s:1 { print(@); clear(@); }'
```

---

## Building a Syscall Latency Tracer

A minimal per-syscall latency tracer that shows p50/p99 without installing any agents:

```bash
bpftrace -e '
tracepoint:raw_syscalls:sys_enter {
  @enter[tid] = nsecs;
  @syscall[tid] = args->id;
}
tracepoint:raw_syscalls:sys_exit /@enter[tid]/ {
  $latency_us = (nsecs - @enter[tid]) / 1000;
  if ($latency_us > 1000) {
    printf("SLOW: pid=%-6d comm=%-16s syscall=%-4d latency=%d us\n",
      pid, comm, @syscall[tid], $latency_us);
  }
  @latency_by_syscall[@syscall[tid]] = hist($latency_us);
  delete(@enter[tid]);
  delete(@syscall[tid]);
}
interval:s:10 {
  print(@latency_by_syscall);
  clear(@latency_by_syscall);
}'
```

This catches slow `fsync()` calls (syscall 74), `epoll_wait()` wakeup latency, and `futex()` contention without any application changes.

---

## Cilium, Falco, and Pixie

### Cilium: eBPF-Native Pod Networking

```text
Traditional kube-proxy:
  ClusterIP DNAT via iptables (O(N) rules, global lock)

Cilium replaces iptables with eBPF:
  - TC hook on veth ingress: packet arrives from pod
    → BPF program lookup in bpf_lb_map (Service → Endpoint)
    → DNAT in BPF (single map lookup, O(1))
    → redirect to destination veth (bpf_redirect_peer())

  - Identity-based policy:
    Each pod has a numeric identity (hash of labels).
    Policy stored in bpf_policy_map[{src_identity, dst_identity, proto, port}]
    TC BPF program checks policy map before forwarding.
    No iptables rules: policy enforcement at O(1).

  - WireGuard encryption:
    TC BPF intercepts inter-node traffic,
    encrypts with in-kernel WireGuard (since Cilium 1.10).
```

### Falco: Runtime Security

```text
Falco architecture:
  Kernel module or eBPF probe (sys_enter tracepoints)
       |
       v
  gRPC stream of syscall events → Falco engine (userspace)
       |
       v
  Rules engine: YAML rules match on (syscall, process, container, fields)
       |
       +── Default rules detect:
           - Container writing to /etc (exec in container)
           - Unexpected outbound network connection from web container
           - Shell spawned inside container
           - Sensitive file read (/etc/shadow, /etc/kubernetes/pki/)

  Example rule:
    - rule: Terminal shell in container
      desc: A shell was used as the entrypoint/exec point into a container
      condition: >
        spawned_process and container and proc.name = bash and
        not user_known_terminal_shell_in_container_conditions
      output: >
        A shell was spawned in a container (user=%user.name %container.info
        shell=%proc.name parent=%proc.pname cmdline=%proc.cmdline)
      priority: NOTICE
```

### Pixie: Continuous Profiling and Auto-Instrumentation

```text
Pixie uses uprobes to instrument applications without code changes:
  - Go HTTP servers: uprobe on net/http.(*connReader).Read
      → captures request headers, response code, latency
  - gRPC: uprobe on google.golang.org/grpc/internal/transport
  - PostgreSQL: uprobe on libpq query entry points
  - OpenSSL: uprobe on SSL_read/SSL_write (captures plaintext after decrypt)

Pixie data pipeline:
  uprobes capture → eBPF ring buffer → Pixie Edge Module (Kelvin)
  → PEM (Pixie Edge Module) in-memory columnar store (Arrow format)
  → query via PxL (Pixie Query Language, Python-based)

No sampling: captures every request (bounded by ring buffer size).
Overhead: ~2-3% CPU for typical microservice workloads.
```

---

## Debugging

### Scenario 1: "My pod is slow but CPU/memory look fine" — find the kernel latency

```bash
# Find slow syscalls from a specific container's PIDs
CONTAINER_PID=$(docker inspect --format '{{.State.Pid}}' <container_name>)

docker run -it --rm --privileged ubuntu:24.04 bash -c "
apt-get install -y bpftrace -q &&
bpftrace -e '
tracepoint:raw_syscalls:sys_enter /pid == ${CONTAINER_PID}/ {
  @start[tid, args->id] = nsecs;
}
tracepoint:raw_syscalls:sys_exit /pid == ${CONTAINER_PID} && @start[tid, args->id]/ {
  \$lat = (nsecs - @start[tid, args->id]) / 1000;
  if (\$lat > 5000) {
    printf(\"slow syscall=%d lat=%dµs\n\", args->id, \$lat);
  }
  delete(@start[tid, args->id]);
}' "
```

### Scenario 2: Which process is causing excessive page faults (CPU soft page fault overhead)?

```bash
docker run -it --rm --privileged ubuntu:24.04 bash -c "
apt-get install -y bpftrace -q &&
bpftrace -e '
software:page-fault:1 { @[comm, pid] = count(); }
interval:s:5 { print(@); clear(@); exit(); }'"
```

### Scenario 3: Detect container trying to access host paths (Falco-style detection)

```bash
docker run -it --rm --privileged ubuntu:24.04 bash -c "
apt-get install -y bpftrace -q &&
bpftrace -e '
tracepoint:syscalls:sys_enter_openat /str(args->filename) != \"\"/ {
  if (str(args->filename) =~ \"/etc/passwd\" ||
      str(args->filename) =~ \"/proc/[0-9]*/mem\") {
    printf(\"ALERT: comm=%s pid=%d file=%s\n\", comm, pid, str(args->filename));
  }
}'"
```

### Scenario 4: Find which process is making the most DNS queries

```bash
# DNS goes over UDP port 53; trace connect to port 53
docker run -it --rm --privileged ubuntu:24.04 bash -c "
apt-get install -y bpftrace -q &&
bpftrace -e '
tracepoint:syscalls:sys_enter_connect {
  \$sa = (struct sockaddr_in *)args->uservaddr;
  if (\$sa->sin_port == 0x3500) { // port 53 big-endian
    @[comm] = count();
  }
}
interval:s:5 { print(@); exit(); }'"
```

---

## Checkpoint

**Q1: The BPF verifier rejects your program with "back-edge detected." You have a `for` loop iterating over a fixed-size array. What's the actual constraint and how do you fix it?**

A: The verifier performs a DAG (Directed Acyclic Graph) check on the CFG. A back-edge means the loop's backward branch is not provably bounded. Even if you iterate a fixed-size array, the verifier must statically prove the trip count. Fix: use `bpf_loop()` helper (Linux 5.17+) for bounded loops, or manually unroll, or use `#pragma unroll` directive to unroll at compile time (LLVM). For simple counters, restructure as a countdown (`for i from N to 0`) with a known initial bound. The verifier tracks the range of loop counter registers; if it can prove the counter decrements to 0, it allows the loop.

**Q2: Why does bpftrace use tracepoints rather than kprobes for production scripts, and when is a kprobe required?**

A: Tracepoints are explicitly placed by kernel developers at stable semantic points (syscall entry/exit, scheduler events, block I/O) and are part of the documented ABI — they're guaranteed not to disappear between minor kernel versions. kprobes attach to arbitrary kernel functions by name or address, which can be inlined, renamed, or removed in any kernel update. A script using `kprobe:do_sys_open` breaks when the kernel renames it to `do_sys_openat2` (which happened in 5.6). Use kprobes when: (a) no tracepoint covers the event you need, (b) you need a specific kernel data structure not exposed by any tracepoint, or (c) you're on a development setup and can tolerate breakage.

**Q3: Explain what BTF is and why a Cilium BPF program compiled on kernel 5.15 can run correctly on a 5.4 node.**

A: BTF (BPF Type Format) is a compact binary representation of kernel type information — struct layouts, enum values, function signatures. Linux kernels since ~5.4 embed their own BTF in `/sys/kernel/btf/vmlinux`. When libbpf loads an eBPF program compiled with CO-RE, it reads the program's local BTF (describing the kernel structs as seen at compile time) and the target kernel's BTF. It then computes the offset of every accessed struct field in the target kernel and patches the BPF bytecode's load instructions to use the correct offsets. Net result: a single binary works across kernel versions without recompilation.

**Q4: Cilium claims O(1) Service load balancing vs iptables O(N). Explain the data structure difference and the actual O notation for each.**

A: iptables PREROUTING rules are evaluated as a linear chain. For a Service with E endpoints, kube-proxy inserts E rules with statistic mode random. Each new connection evaluates rules sequentially from the top until a match — worst case O(S * E) where S is total Services. The global `xt_lock` serializes rule evaluation across CPUs. BPF hash maps use a hash table with O(1) average lookup: a single `bpf_map_lookup_elem(bpf_lb_map, &5tuple)` returns the endpoint directly, with per-CPU data structures avoiding lock contention. At 10K Services × 10 endpoints = 100K iptables rules, the difference is 100K comparisons vs 1 hash lookup per new connection.

**Q5: A bpftrace script outputs correct data for the first 10 seconds then stops emitting events. The process you're tracing is still running. What's the most likely cause?**

A: Ring buffer (perf buffer) overflow. By default, bpftrace uses a perf ring buffer per CPU for event output (`printf`/`bpf_perf_event_output`). If the userspace consumer (bpftrace's read loop) can't drain events as fast as the kernel produces them, the ring buffer fills and events are dropped — no error is raised, the program silently loses events. Solutions: (1) reduce event volume with more selective filters (`/comm == "myapp"/`); (2) increase buffer size with `bpftrace --perf-rb-pages 128`; (3) replace per-event printf with aggregation maps (`@[comm] = count()`) which accumulate in kernel-side maps with no ring buffer — print once at interval or exit.
