# eBPF Syscall Counter

The security team got a PagerDuty alert at 02:15: "Unknown process executing binaries at 50 execve/sec on node xyz." Without eBPF tooling, the investigation took 45 minutes of manual log-grep and ps snapshots. With the right bpftrace script it would have been a 30-second one-liner. The process was a misconfigured CI agent running shell scripts in a loop — harmless but noisy. This challenge builds that one-liner.

---

## Environment

This challenge runs inside a **privileged Linux Docker container** named `dojo-kernel-ebpf`. macOS cannot run eBPF programs natively.

```bash
# Setup (from kube-dojo root)
bash courses/course-44-linux-kernel/challenges/08-ebpf-syscall-counter/setup.sh

# Enter the environment
docker exec -it dojo-kernel-ebpf bash

# When ready to verify (from outside the container)
bash courses/course-44-linux-kernel/challenges/08-ebpf-syscall-counter/verify.sh
```

---

## Mission

Write a **bpftrace script** that:

1. Hooks the `tracepoint:syscalls:sys_enter_execve` tracepoint
2. Counts each call by process name (`comm`)
3. After 10 seconds, prints the per-process count map and exits

Save your solution as `/opt/solution.bt` **inside the container**. The verify.sh script runs it against a known workload and checks that the output contains at least 3 lines of count data.

---

## Why It Matters

`execve` is the syscall that spawns new processes. Every `bash -c "..."`, every `ls`, every `cat` goes through it. Counting `execve` per process over a short window answers:

- Is something in a fork bomb loop?
- Which service is shell-spawning at high rate? (PHP/Python CGI, shell-based health checks)
- Did a container escape execute a new binary?

The Falco security tool uses exactly this tracepoint in its default ruleset. The `execsnoop` BCC tool is a more polished version of what you're building here.

---

## eBPF Architecture

```text
  Userspace                    Kernel
  ─────────────────────        ──────────────────────────────────
  bpftrace source code         eBPF bytecode
         │                            │
         │  bpftrace compiles         │  Verifier checks:
         │  to bytecode    ─────────► │   - no unbounded loops
         │                            │   - all memory accesses bounded
         │                            │   - no sleeping
         │                            │
         │                     JIT compiler → native machine code
         │                            │
         │  reads maps                │  program runs at attach point
         │ ◄─────────────── BPF maps ─┤  (tracepoint fires per execve)
         │                            │
         │  printf output             │  writes to map on each hit
         ▼
  terminal output
```

The eBPF verifier is the gatekeeper. It statically analyzes your program and rejects anything that could crash the kernel: infinite loops, out-of-bounds pointer arithmetic, calling non-whitelisted helpers. This is what makes eBPF safe to load without kernel recompilation.

---

## bpftrace Language Primer

bpftrace has an awk-like syntax: `probe { action }`.

### Probe types

```text
  tracepoint:subsystem:event_name    — stable kernel tracepoints
  kprobe:function_name               — dynamic kernel function entry
  kretprobe:function_name            — dynamic kernel function return
  uprobe:path:function_name          — userspace function entry
  interval:s:N                       — timer fires every N seconds
  END                                — when the program exits
```

### Built-in variables

| Variable | Meaning |
|----------|---------|
| `comm`   | Current task's name (comm field of task_struct) |
| `pid`    | Current task's PID |
| `tid`    | Current task's thread ID |
| `uid`    | Effective UID |
| `args`   | Tracepoint or kprobe arguments (struct pointer) |
| `retval` | Return value (kretprobe/uretprobe only) |

### Map operations

```text
  @name = value          — scalar map (one value)
  @name[key] = value     — hash map (keyed by key)
  @name[key]++           — increment
  @name[key] = count()   — BPF helper: atomic increment
  print(@name)           — print entire map, sorted descending
  clear(@name)           — clear all entries
  delete(@name[key])     — remove one entry
```

### Map types (behind the scenes)

- `@name[key] = count()` uses BPF_MAP_TYPE_HASH
- `@name = hist(value)` uses BPF_MAP_TYPE_HASH + log2 bucketing
- `@name = lhist(value, min, max, step)` uses linear histogram

---

## The Tracepoint

```bash
# List all syscall tracepoints
bpftrace -l 'tracepoint:syscalls:*'

# Inspect the execve tracepoint arguments
bpftrace -lv 'tracepoint:syscalls:sys_enter_execve'
```

Expected output:
```text
tracepoint:syscalls:sys_enter_execve
    int __syscall_nr
    const char * filename
    const char *const * argv
    const char *const * envp
```

You can access `args->filename` as the binary being executed. For the counter, `comm` (the calling process) is more useful.

---

## Template

A starter is at `/opt/template.bt` inside the container:

```text
// Count execve per process over 10 seconds
tracepoint:syscalls:sys_enter_execve
{
  // Hint: use @counts[comm] to count by process name
  // YOUR CODE HERE
}

interval:s:10
{
  // Hint: print(@counts) then exit()
  // YOUR CODE HERE
}
```

Fill in the two blanks, save your result to `/opt/solution.bt`, then run verify.sh.

---

## Workload

The workload script at `/opt/workload.sh` runs a known mix of commands. When verify.sh runs, it starts your bpftrace script, then runs the workload three times over the 10-second window. Your output should show at least `ls`, `uname`, `cat`, `hostname`, `id` with counts > 0.

---

## Running Manually

```bash
# Inside the container:
bpftrace /opt/solution.bt &
bash /opt/workload.sh
bash /opt/workload.sh
# wait for the interval:s:10 to fire
# output appears and bpftrace exits
```

Expected output shape:
```text
@counts[ls]: 15
@counts[cat]: 15
@counts[uname]: 15
@counts[id]: 15
@counts[hostname]: 15
@counts[bash]: 3
```

---

## Connection to Production Tools

| Tool | eBPF attach point | What it does |
|------|------------------|--------------|
| `execsnoop` (BCC) | `sys_enter_execve` | Full exec logging: process, args, PID, PPID |
| Falco | `sys_enter_execve` + others | Anomaly detection rules on syscall patterns |
| Cilium | TC eBPF on veth | Replaces kube-proxy iptables with eBPF datapath |
| Pixie | uprobes on Go/Python | Auto-instrumentation without code changes |
| `opensnoop` | `sys_enter_openat` | File open tracing |
| `biolatency` | block I/O tracepoints | Block I/O latency histogram |

---

## Debugging

**bpftrace: cannot open BTF: No such file or directory**

The container needs `--privileged` and Linux kernel 5.8+ for full BTF support. If running on an older kernel, try `bpftrace --no-btf`.

**Permission denied when loading program**

Ensure the container was started with `--privileged` and `--security-opt seccomp=unconfined`. Check: `cat /proc/sys/kernel/perf_event_paranoid` should be <= 2.

**Output is empty after 10 seconds**

Check if the workload ran: does `ps aux` show any of the expected binaries? Try running `bpftrace -e 'tracepoint:syscalls:sys_enter_execve { printf("%s\n", comm); }'` manually to see if execve hits are happening.

**bpftrace: map @counts is empty**

If your probe body is `@counts[comm]++` without `= count()`, it still works (++ and count() are equivalent in bpftrace). Make sure the probe is attached: add a `printf("hit\n")` as a debug line.

---

## Checkpoint

**Q1: What is the difference between a tracepoint and a kprobe?**

Tracepoints are explicitly placed by kernel developers at stable locations with stable argument structs — they won't break when the kernel is updated. Kprobes are dynamically inserted at any kernel function entry by patching the first instruction with an INT3. Kprobes are more powerful but can silently stop working after a kernel update if the function is renamed or inlined.

**Q2: Why can't you have an infinite loop in an eBPF program?**

The BPF verifier performs static analysis and proves program termination by walking all paths. Any backedge (jump to an earlier instruction without a bounded iteration count) is rejected. The verifier must be able to bound the number of instructions executed in one invocation.

**Q3: What is BTF and why does CO-RE need it?**

BTF (BPF Type Format) is a compact encoding of kernel type information embedded in the kernel binary (similar to DWARF but much smaller). CO-RE (Compile Once, Run Everywhere) uses BTF to adjust struct field offsets at load time — the BPF program was compiled against a specific kernel's struct layout, but the loader patches the offsets to match the running kernel's BTF. This means one compiled BPF binary works across kernel versions without recompilation.

**Q4: How would you extend this to also capture the filename of the binary being executed?**

Add `args->filename` as a second dimension: `@by_path[str(args->filename)] = count();` — but be careful: `str()` on a kernel pointer reads from kernel memory, which requires the pointer to be valid. For execve, `args->filename` is a valid userspace pointer, so use `str(args->filename)` (bpftrace dereferences userspace pointers safely).

**Q5: What privilege is needed to load eBPF programs in production?**

`CAP_BPF` (Linux 5.8+) for most program types, or `CAP_SYS_ADMIN` on older kernels. Perf-event-related programs also need `CAP_PERFMON`. Running as root with `--privileged` grants all of these. In production, you'd grant only `CAP_BPF` + `CAP_PERFMON` to the eBPF-using process.
