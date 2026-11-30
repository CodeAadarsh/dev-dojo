# The Syscall Boundary: Where Your Code Enters the Kernel

In 2017, Cloudflare suffered a data leak where HTTP responses contained fragments of unrelated users' private keys and cookies. The root cause: a bug in `cf-html-parser` corrupted a pointer, and the subsequent memory read crossed into kernel-mapped pages via `/dev/mem`-adjacent paths. Understanding the user/kernel boundary — what is mapped where, what instructions trigger the crossing, and what the kernel enforces — is prerequisite knowledge for debugging any class of memory, security, or performance issue in production Linux systems.

This module traces a single `open()` call from glibc to kernel VFS and back, examining every layer of the transition mechanism.

---

## The Privilege Model: Rings Are Hardware, Not Abstractions

x86-64 hardware implements four privilege rings (0–3). Linux uses only ring 0 (kernel) and ring 3 (user). Ring enforcement is not an OS convention — it is enforced by the CPU. Specific instructions (`IN`, `OUT`, `HLT`, `LGDT`, writing to CR3) fault with `#GP` if executed from ring 3. When the CPU is executing ring-3 code, segment selectors point to user GDT entries with the DPL (descriptor privilege level) field set to 3; `CS.RPL` (current privilege level) equals 3.

The critical implication for Kubernetes workloads: a container's PID 1, even running as uid 0, executes in ring 3. The kernel is the only code in ring 0. Seccomp filters, AppArmor, and SELinux all operate at the syscall boundary — they intercept the moment a ring-3 process requests ring-0 services.

```text
                 VIRTUAL ADDRESS SPACE (per process)
  0x0000000000000000 ─────────────────────────────
  │  user stack (grows down)                      │
  │  shared libs (.so mapped regions)             │  Ring 3
  │  heap                                         │  (CPL = 3)
  │  BSS / data / text                            │
  │  [vvar] [vdso]  ← kernel-mapped, user-read    │
  0x00007fffffffffff ─────────────────────────────
                           HOLE (non-canonical)
  0xffff800000000000 ─────────────────────────────
  │  kernel text (vmlinux)                        │
  │  kernel data, bss                             │  Ring 0
  │  direct-map physmem (PAGE_OFFSET)             │  (CPL = 0)
  │  vmalloc, modules                             │
  0xffffffffffffffff ─────────────────────────────

  User code cannot READ kernel addresses — page table entries
  for 0xffff8000... have User bit = 0. KPTI adds a second
  page table (shadow) that maps ONLY the syscall trampoline.
```

KPTI (Kernel Page Table Isolation), merged for Meltdown mitigation, means user-space page tables map almost nothing of kernel space. The syscall entry trampoline lives in a small PGD entry that is present in the user page table — just enough to handle the transition before CR3 is switched to the full kernel page table.

---

## int 0x80 → sysenter → syscall: The Instruction History

Three mechanisms have existed for x86 syscalls:

**int 0x80** (32-bit Linux, still works in 32-bit compat mode): a software interrupt. The IDT entry at vector 128 points to the kernel trap handler. The CPU does a full ring transition (save SS, ESP, EFLAGS, CS, EIP to TSS), then jumps. Expensive: ~300ns because the TSS lookup is a memory operation and the IDT dispatch pipeline cannot speculate through it.

**sysenter/sysexit** (Pentium II): Intel fast-syscall. Uses three MSRs: `SYSENTER_CS_MSR`, `SYSENTER_ESP_MSR`, `SYSENTER_EIP_MSR`. Single instruction loads CS from MSR, jumps to EIP from MSR. Faster but awkward on x86-64 (AMD ignored it; Intel uses `syscall` instead on 64-bit).

**syscall/sysret** (AMD64, the current path): The modern path, used by all 64-bit Linux processes. The `syscall` instruction:
1. Saves `RIP` → `RCX`, saves `RFLAGS` → `R11`
2. Masks RFLAGS using `IA32_FMASK` MSR (clears IF — interrupts disabled during entry trampoline)
3. Loads `CS`/`SS` from `IA32_STAR` MSR (segment selectors, ring 0 values)
4. Jumps to `IA32_LSTAR` MSR — this is the kernel syscall entry point

```text
  USER                           KERNEL
  ──────────────────────────────────────────────────────
  glibc wrapper
    MOV rax, __NR_openat (257)
    MOV rdi, AT_FDCWD
    MOV rsi, "/etc/passwd"
    MOV rdx, O_RDONLY
    SYSCALL ──────────────────► entry_SYSCALL_64         (arch/x86/entry/entry_64.S)
                                  swapgs                  (swap GS.base → kernel percpu)
                                  mov %rsp, PER_CPU(rsp_scratch)
                                  mov PER_CPU(cpu_current_top_of_stack), %rsp
                                  pushq $ __USER_DS      (save user SS)
                                  pushq rsp_scratch      (save user RSP)
                                  push R11               (save user RFLAGS)
                                  pushq $ __USER_CS      (save user CS)
                                  pushq %rcx             (save user RIP)
                                  pushq %rax             (syscall number)
                                  SAVE_REGS
                                  call do_syscall_64
                                      sys_call_table[rax](args...)
                                      → __x64_sys_openat
                                  RESTORE_REGS
    ◄─────────────────────────── sysretq
  MOV return value from rax
  (glibc checks for negative,
   sets errno, returns -1)
```

The kernel stack switch happens before any C code runs. `PER_CPU(cpu_current_top_of_stack)` stores the top-of-stack pointer for each CPU, and the entry trampoline atomically pivots `RSP` to it. The user's `RSP`, `RIP`, and `RFLAGS` are pushed onto the kernel stack, forming the `pt_regs` struct that `do_syscall_64` receives as a pointer.

---

## vDSO: Syscalls Without Crossing the Boundary

Some syscalls have no side effects in kernel state — they only read kernel data. `clock_gettime(CLOCK_REALTIME, ...)` falls in this category: the kernel just reads from `timekeeper.wall_time`, a value that is updated by the timer interrupt handler.

The kernel maps a small read-only executable page — the vDSO (virtual dynamic shared object) — into every process's address space. This page contains hand-written assembly that reads from a kernel-managed `vvar` page (also mapped read-only into user space).

```text
  Process address space
  ┌──────────────────────────────────────────┐
  │  ...                                     │
  │  [vdso]  0x7f...  rwxp  (executable)     │  contains __vdso_clock_gettime()
  │  [vvar]  0x7f...  r--p  (read-only data) │  contains struct vsyscall_gtod_data
  │  ...                                     │
  └──────────────────────────────────────────┘

  __vdso_clock_gettime():
    1. read vvar->seq (seqlock, check even)
    2. read vvar->wall_time_sec / wall_time_nsec
    3. read TSC (RDTSC), multiply by vvar->mult, shift by vvar->shift
    4. verify seqlock unchanged
    5. return computed time — zero kernel crossings
```

To confirm: `strace` will show `clock_gettime` NOT appearing if the vDSO path is taken. Force a real syscall: `LD_PRELOAD='' strace -e trace=clock_gettime date` — you'll see zero syscall hits because glibc routes through vDSO by default. To defeat vDSO: `LD_PRELOAD=/dev/null strace -e trace=clock_gettime -f -- sh -c 'LD_PRELOAD=libc_nosysenter.so date'` — impractical in production, but informative.

Practical vDSO profiling — if `clock_gettime` is in a hot loop:

```bash
# In a privileged container or kind node:
docker run --rm --privileged ubuntu:24.04 bash -c '
  apt-get install -y linux-tools-generic 2>/dev/null | tail -1
  cat /proc/self/maps | grep vdso
'
# Output:
# 7ffca5b2a000-7ffca5b2c000 r-xp 00000000 00:00 0  [vdso]
# 7ffca5b2c000-7ffca5b2e000 r--p 00000000 00:00 0  [vvar]
```

---

## Tracing open(): From strace to Kernel Source

```bash
docker run --rm --privileged ubuntu:24.04 bash -c '
  apt-get install -y strace -q
  strace -e trace=openat -P /etc/passwd cat /etc/passwd
'
```

Annotated output:

```text
openat(AT_FDCWD, "/etc/passwd", O_RDONLY) = 3
│       │        │               │          └─ return: fd 3 (success)
│       │        │               └─ flags: read-only
│       │        └─ path argument
│       └─ dirfd: AT_FDCWD = -100 (use cwd as base for relative paths)
└─ syscall: openat (NR 257 on x86-64, NOT open which is deprecated/removed)

Kernel call chain:
  __x64_sys_openat
  └─ do_sys_openat2(dfd=AT_FDCWD, filename, &how)
     └─ do_filp_open(dfd, filename, &op)
        ├─ path_openat()           // path resolution (walk dentry cache)
        │  ├─ link_path_walk()     // "/" → "etc" → "passwd" (dentry lookups)
        │  └─ do_open()            // permission checks (DAC → LSM hooks)
        └─ vfs_open(path, file)    // calls inode->i_fop->open (ext4_file_open)
           └─ returns struct file* → fd installed in fdtable
```

**Full strace with timing to see syscall cost:**

```bash
docker run --rm --privileged ubuntu:24.04 bash -c '
  strace -T -e trace=openat ls /etc/hostname 2>&1 | head -5
'
# Example output:
# openat(AT_FDCWD, "/etc/ld.so.cache", O_RDONLY|O_CLOEXEC) = 3 <0.000018>
# openat(AT_FDCWD, "/lib/x86_64-linux-gnu/libselinux.so.1", O_RDONLY|O_CLOEXEC) = 3 <0.000041>
# openat(AT_FDCWD, "/lib/x86_64-linux-gnu/libc.so.6", O_RDONLY|O_CLOEXEC) = 3 <0.000029>
# -T shows time spent in syscall (< 1 µs for cached inodes)
```

**Tracing an nginx worker to find unexpected file opens:**

```bash
docker run --rm --privileged ubuntu:24.04 bash -c '
  apt-get install -y nginx strace -q
  nginx &
  NGINX_PID=$!
  sleep 1
  strace -f -e trace=openat -p $NGINX_PID 2>&1 | head -20
'
# -f follows forks (worker processes)
# Look for openat on /proc, /dev, /etc/ssl — these indicate TLS reload paths
# If you see openat on /etc/shadow, that is a security finding
```

---

## errno: Thread-Local Error Propagation

The kernel returns a negative integer on error: `-ENOENT` = -2, `-EACCES` = -13, `-EAGAIN` = -11. The glibc wrapper converts:

```c
// glibc syscall wrapper (simplified):
long __syscall_openat(int dfd, const char *path, int flags) {
    long ret = syscall(SYS_openat, dfd, path, flags);
    if (ret < 0) {
        errno = -ret;   // errno is __thread long — TLS variable
        return -1;
    }
    return ret;
}
```

`errno` is a TLS variable — each thread has its own. The `fs` segment register points to the TLS block; `errno` is at a fixed offset within it. This is why checking `errno` after a failed syscall is thread-safe even without locks.

```bash
# Confirm errno address differs per thread:
docker run --rm ubuntu:24.04 python3 -c "
import ctypes, threading
libc = ctypes.CDLL('libc.so.6')
def show():
    import ctypes
    # errno_location() returns address of this thread's errno
    f = ctypes.CFUNCTYPE(ctypes.POINTER(ctypes.c_int))
    fn = f(('__errno_location', ctypes.CDLL('libc.so.6')))
    print(f'thread {threading.current_thread().name}: errno addr = {hex(ctypes.addressof(fn()[0]))}')
threads = [threading.Thread(target=show) for _ in range(3)]
[t.start() for t in threads]; [t.join() for t in threads]
"
# Output: each thread shows a DIFFERENT address
```

---

## Context Switch Cost: Why Syscalls Are Not Free

A syscall is not a full context switch (task_struct swap), but it still has cost:

| Operation | Cost |
|-----------|------|
| `syscall` instruction alone | ~15 ns |
| Kernel entry + exit (KPTI CR3 switch) | ~100–300 ns |
| Full context switch (scheduler picks new task) | ~1–10 µs |
| L1/L2 TLB flush on CR3 switch | 50–200 ns |

```bash
# Measure context switch rate for a process:
docker run --rm --privileged ubuntu:24.04 bash -c '
  apt-get install -y linux-tools-generic -q 2>/dev/null
  # Count context switches for a simple loop:
  perf stat -e context-switches,cs,migrations dd if=/dev/zero of=/dev/null bs=1M count=100 2>&1 | grep -E "context|migra|cs"
'
# Expected output:
#         247      context-switches          #    0.123 M/sec
#         247      cs
#           3      migrations
```

A high-frequency microservice making 100K RPC/s each triggering 3–5 syscalls burns ~15M syscalls/s. At 200ns each that is 3ms/s of pure syscall overhead per core — not negligible. This is why `io_uring` (batched async I/O avoiding per-op syscalls), `BPF` (run code in kernel to avoid round trips), and vDSO exist.

```text
  Syscall cost breakdown (approximate, Skylake, KPTI on):

  User:   SYSCALL instruction            ~  5 ns
  Kernel: swapgs + CR3 switch            ~ 50 ns
  Kernel: entry trampoline + push regs   ~ 20 ns
  Kernel: dispatch to sys_openat         ~ 10 ns
  Kernel: actual work (VFS lookup)       ~200 ns  (cached)
  Kernel: return path + CR3 restore      ~ 50 ns
  User:   SYSRET + glibc wrapper         ~ 10 ns
                                         ────────
                                         ~345 ns  total (cache-warm)
```

---

## Debugging

### Scenario 1: "My service is slow and I don't know why"

```bash
# Count syscalls per second for running process:
docker run --rm --privileged ubuntu:24.04 bash -c '
  sleep 100 &
  SPID=$!
  # Watch syscall rate:
  strace -c -p $SPID &
  STRACE_PID=$!
  sleep 5
  kill $STRACE_PID
'
# strace -c prints a summary: calls, errors, microseconds per syscall type
# High %time on futex = lock contention; high on read/write = I/O bound;
# high on mmap/munmap = allocator churn
```

### Scenario 2: Process calling unexpected syscalls (seccomp audit)

```bash
# Generate a syscall profile to build a seccomp whitelist:
docker run --rm --privileged ubuntu:24.04 bash -c '
  apt-get install -y strace -q
  strace -f -e trace=all -o /tmp/syscalls.log nginx -t
  awk -F"(" "{print \$1}" /tmp/syscalls.log | sort | uniq -c | sort -rn | head -20
'
# Output: sorted syscall frequency — input for your seccomp profile
```

### Scenario 3: EPERM on syscall inside container

```bash
# If a syscall returns EPERM inside container but not outside:
# 1. Check seccomp profile:
docker inspect <container_id> | jq '.[].HostConfig.SecurityOpt'
# 2. Check capability set:
docker run --rm ubuntu:24.04 grep Cap /proc/self/status
# 3. Use strace to find the exact syscall:
strace -e trace=prctl,capget,capset yourprogram 2>&1 | grep -v '= 0$'
```

### Scenario 4: vDSO not being used

```bash
# If you suspect clock_gettime is hitting real syscalls:
docker run --rm ubuntu:24.04 bash -c '
  strace -c date 2>&1 | grep clock
'
# Should show 0 clock_gettime calls if vDSO is working
# If you see nonzero: check /proc/sys/kernel/perf_event_paranoid or seccomp blocking vDSO
```

---

## Checkpoint

**Q1: The `syscall` instruction saves the return address to RCX and RFLAGS to R11. Why does glibc use these registers, and what constraint does this impose on syscall arguments?**

The `sysret` instruction restores RIP from RCX and RFLAGS from R11. This means glibc cannot pass a syscall argument in RCX (it would be clobbered on return). The Linux x86-64 ABI uses: rax=syscall number, rdi, rsi, rdx, r10, r8, r9 for args 1–6. Note r10, not rcx (the standard C ABI uses rcx for arg 4). System calls have at most 6 arguments by convention — a constraint that falls out of this register layout.

**Q2: A process calls `clock_gettime(CLOCK_MONOTONIC, &ts)` in a tight loop. Under what condition would this appear in a `strace -c` summary with nonzero calls?**

If the vDSO mapping is absent or the vDSO's seqlock detects a concurrent update too many times and falls back, glibc will fall back to a real `clock_gettime` syscall. More commonly: if the process is running under `ptrace` (including `strace` itself), vDSO code detects it and may fall back to a real syscall. Also: if `VDSO_ENABLED=0` is set or the binary was statically linked against an old glibc that does not use vDSO.

**Q3: `open()` is listed as syscall NR 2 on x86-64, but `strace` shows `openat`. Why?**

`open()` was removed from the x86-64 syscall table in Linux 3.3 (the number was not reused, it simply ceased to be dispatched). Glibc's `open()` wrapper calls `openat(AT_FDCWD, path, flags)` — NR 257. The older `open` NR 2 still exists in the table on some kernels for compat but glibc never emits it on 64-bit. `strace` shows what the process actually invoked, not the C symbol name.

**Q4: KPTI forces a CR3 switch on every syscall. Why can't the kernel just keep a single page table that maps both user and kernel space with appropriate permissions?**

Meltdown (CVE-2017-5754) demonstrated that speculative execution could read kernel memory via a cache timing side-channel even when the page table permission bits would cause a fault on the actual access. Because the fault happens after speculative execution has already read the data into cache, the data was observable via timing. The fix is to ensure kernel pages are simply not present in the user-space page table — not just protected. KPTI achieves this. The CR3 switch cost (~50–100ns) is the price paid for this isolation.

**Q5: Why does `errno` need to be thread-local rather than a global variable?**

If two threads make concurrent syscalls and both fail, they would race to write a global `errno`. Thread A's error would be overwritten by Thread B before Thread A's glibc wrapper could read it. TLS solves this: each thread's `errno` is at a unique address in its TLS block, making error propagation lock-free and race-free. The kernel itself never touches `errno` — it only returns a negative integer; the per-thread errno is entirely a glibc convention.

---

## Syscall Number Stability and Audit

Syscall numbers are ABI-stable — the kernel never changes them once assigned. `SYS_read = 0`, `SYS_write = 1`, `SYS_open = 2` have been constant on x86-64 since the ABI was established. This stability is what makes seccomp BPF filters durable across kernel versions.

```bash
# View the x86-64 syscall table:
docker run --rm ubuntu:24.04 bash -c '
  # ausyscall maps names to numbers:
  apt-get install -y auditd -q 2>/dev/null
  ausyscall x86_64 openat     # → 257
  ausyscall x86_64 --dump | grep -E "^(0 |1 |2 )" | head -5
'
# Alternatively, /usr/include/asm/unistd_64.h lists all numbers
# Or: grep __NR_ /usr/include/x86_64-linux-gnu/asm/unistd_64.h | head -10

# Audit all syscalls from a process for seccomp profile building:
docker run --rm --privileged ubuntu:24.04 bash -c '
  apt-get install -y auditd strace -q 2>/dev/null
  # strace -ff traces children too; -e trace=all captures everything:
  strace -ff -e trace=all -o /tmp/trace nginx -g "daemon off;" &
  sleep 3
  kill %1
  # Collect unique syscall names across all traced processes:
  sort -u /tmp/trace.* | grep -oP "^[a-z_]+" | sort -u
'
```

Seccomp filter performance: each `seccomp(SECCOMP_SET_MODE_FILTER)` BPF program runs on every syscall entry in O(n) for linear filters, O(log n) for jump tables. A 50-rule seccomp filter adds ~5–15ns per syscall — measurable at high syscall rates but negligible for most workloads. Use `seccomp-bpf` audit mode in staging before production enforcement.
